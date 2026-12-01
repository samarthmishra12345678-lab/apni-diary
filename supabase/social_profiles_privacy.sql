-- Profile IDs are available only to their owner and through an exact-ID search.
alter table public.social_profiles add column photo_path text;
create table public.social_request_settings (user_id uuid primary key references auth.users(id) on delete cascade, preference text not null default 'everyone' check(preference in ('everyone','friend_id','nobody')));
alter table public.social_request_settings enable row level security;
revoke all on public.social_request_settings from public,anon,authenticated;
revoke select on public.social_profiles from authenticated;
grant select(user_id,username,display_name,bio,photo_path,created_at) on public.social_profiles to authenticated;
create function public.social_own_settings() returns table(friend_id text,preference text) language sql stable security definer set search_path=pg_catalog,public as $$ select p.friend_id,coalesce(s.preference,'everyone') from public.social_profiles p left join public.social_request_settings s on s.user_id=p.user_id where p.user_id=auth.uid() $$;
create function public.social_set_request_preference(p_preference text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$ begin if auth.uid() is null or p_preference is null or p_preference not in ('everyone','friend_id','nobody') or not exists(select 1 from public.social_profiles where user_id=auth.uid()) then raise exception 'Invalid setting'; end if; insert into public.social_request_settings(user_id,preference) values(auth.uid(),p_preference) on conflict(user_id) do update set preference=excluded.preference; end $$;
create function public.social_find_friend_id(p_friend_id text) returns table(user_id uuid,username text,display_name text,bio text,photo_path text) language sql stable security definer set search_path=pg_catalog,public as $$ select p.user_id,p.username,p.display_name,p.bio,p.photo_path from public.social_profiles p where auth.uid() is not null and p.friend_id=p_friend_id and p_friend_id ~ '^[0-9]{12}$' $$;
create function public.social_request_by_identifier(p_identifier text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare u uuid:=auth.uid(); target uuid; pref text; is_id boolean:=p_identifier ~ '^[0-9]{12}$'; begin
 if u is null or p_identifier is null or not exists(select 1 from public.social_profiles where user_id=u) then raise exception 'Invalid request'; end if;
 select p.user_id,coalesce(s.preference,'everyone') into target,pref from public.social_profiles p left join public.social_request_settings s on s.user_id=p.user_id where (is_id and p.friend_id=p_identifier) or (not is_id and p.username=lower(p_identifier)) limit 1;
 if target is null or target=u or pref='nobody' or (pref='friend_id' and not is_id) then raise exception 'Unable to send request'; end if;
 if exists(select 1 from public.social_blocks where (blocker=u and blocked=target) or (blocker=target and blocked=u)) then raise exception 'Unable to send request'; end if;
 if public.social_are_friends(u,target) then raise exception 'Already friends'; end if;
 insert into public.social_requests(sender,receiver) values(u,target) on conflict do nothing;
end $$;
revoke execute on function public.social_request_friend(uuid) from authenticated,public;
revoke all on function public.social_own_settings(),public.social_set_request_preference(text),public.social_find_friend_id(text),public.social_request_by_identifier(text) from public;
grant execute on function public.social_own_settings(),public.social_set_request_preference(text),public.social_find_friend_id(text),public.social_request_by_identifier(text) to authenticated;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('profile-photos','profile-photos',false,5242880,array['image/jpeg','image/png','image/webp']);
create policy profile_photo_insert on storage.objects for insert to authenticated with check(bucket_id='profile-photos' and (storage.foldername(name))[1]=auth.uid()::text and array_length(storage.foldername(name),1)=1);
create policy profile_photo_read on storage.objects for select to authenticated using(bucket_id='profile-photos');
create policy profile_photo_delete on storage.objects for delete to authenticated using(bucket_id='profile-photos' and (storage.foldername(name))[1]=auth.uid()::text);
create function public.social_set_photo(p_path text) returns void language plpgsql security definer set search_path=pg_catalog,public,storage as $$ declare u uuid:=auth.uid(); begin if u is null or not exists(select 1 from public.social_profiles where user_id=u) then raise exception 'Save your profile first'; end if; if p_path is not null and (split_part(p_path,'/',1)<>u::text or array_length(string_to_array(p_path,'/'),1)<>2 or not exists(select 1 from storage.objects where bucket_id='profile-photos' and name=p_path and metadata->>'mimetype' in ('image/jpeg','image/png','image/webp'))) then raise exception 'Invalid photo'; end if; update public.social_profiles set photo_path=p_path where user_id=u; end $$;
revoke all on function public.social_set_photo(text) from public;
grant execute on function public.social_set_photo(text) to authenticated;
