-- Voice recordings use the existing private chat media bucket.
update storage.buckets set allowed_mime_types=array['image/jpeg','image/png','image/webp','image/gif','video/mp4','video/webm','video/quicktime','audio/webm','audio/mp4','audio/ogg'] where id='chat-media';
alter table public.social_messages drop constraint social_messages_media_type_check;
alter table public.social_messages add constraint social_messages_media_type_check check (media_type in ('image','video','audio'));
create or replace function public.social_send_media(p_target uuid,p_path text,p_type text) returns uuid language plpgsql security definer set search_path=pg_catalog,public,storage as $$
declare u uuid:=auth.uid();result uuid; object_type text; begin
 if u is null or not public.social_are_friends(u,p_target) then raise exception 'Only friends can message'; end if;
 if p_path is null or p_type is null or p_type not in ('image','video','audio') or split_part(p_path,'/',1)<>u::text or array_length(string_to_array(p_path,'/'),1)<>2 then raise exception 'Invalid media'; end if;
 select metadata->>'mimetype' into object_type from storage.objects where bucket_id='chat-media' and name=p_path;
 if object_type is null or (p_type='image' and object_type not in ('image/jpeg','image/png','image/webp','image/gif')) or (p_type='video' and object_type not in ('video/mp4','video/webm','video/quicktime')) or (p_type='audio' and object_type not in ('audio/webm','audio/mp4','audio/ogg')) then raise exception 'Unsupported media'; end if;
 insert into public.social_messages(sender,receiver,body,media_path,media_type) values(u,p_target,case p_type when 'image' then 'Photo' when 'video' then 'Video' else 'Voice message' end,p_path,p_type) returning id into result;return result;
end $$;
create table public.social_presence (user_id uuid primary key references auth.users(id) on delete cascade, active_at timestamptz not null, typing_to uuid references auth.users(id) on delete set null, typing_at timestamptz);
alter table public.social_presence enable row level security;
revoke all on public.social_presence from public,anon,authenticated;
create function public.social_presence_ping(p_typing_to uuid default null) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare u uuid:=auth.uid(); begin
 if u is null then raise exception 'Login required'; end if;
 if p_typing_to is not null and not public.social_are_friends(u,p_typing_to) then raise exception 'Invalid chat'; end if;
 insert into public.social_presence(user_id,active_at,typing_to,typing_at) values(u,now(),p_typing_to,case when p_typing_to is not null then now() else null end) on conflict(user_id) do update set active_at=excluded.active_at,typing_to=excluded.typing_to,typing_at=excluded.typing_at;
end $$;
create function public.social_presence_get(p_peer uuid) returns table(online boolean,typing boolean) language plpgsql security definer set search_path=pg_catalog,public as $$
declare u uuid:=auth.uid(); begin
 if u is null or p_peer is null or not public.social_are_friends(u,p_peer) then raise exception 'Invalid chat'; end if;
 return query select coalesce(p.active_at>now()-interval '40 seconds',false),coalesce(p.typing_to=u and p.typing_at>now()-interval '8 seconds',false) from (select 1) x left join public.social_presence p on p.user_id=p_peer;
end $$;
revoke all on function public.social_presence_ping(uuid),public.social_presence_get(uuid) from public;
grant execute on function public.social_presence_ping(uuid),public.social_presence_get(uuid) to authenticated;
