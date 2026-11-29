-- Private media storage for direct messages. Files are not end-to-end encrypted.
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types) values ('chat-media','chat-media',false,10485760,array['image/jpeg','image/png','image/webp','image/gif','video/mp4','video/webm','video/quicktime']);
alter table public.social_messages add column media_path text unique, add column media_type text check (media_type in ('image','video')), add constraint social_media_shape check ((media_path is null and media_type is null) or (media_path is not null and media_type is not null));
create policy chat_media_upload on storage.objects for insert to authenticated with check (bucket_id='chat-media' and (storage.foldername(name))[1]=auth.uid()::text and array_length(storage.foldername(name),1)=1);
create policy chat_media_read on storage.objects for select to authenticated using (bucket_id='chat-media' and ((storage.foldername(name))[1]=auth.uid()::text or exists (select 1 from public.social_messages m where m.media_path=name and auth.uid() in (m.sender,m.receiver))));
create policy chat_media_delete on storage.objects for delete to authenticated using (bucket_id='chat-media' and (storage.foldername(name))[1]=auth.uid()::text);
create function public.social_send_media(p_target uuid,p_path text,p_type text) returns uuid language plpgsql security definer set search_path=pg_catalog,public,storage as $$
declare u uuid:=auth.uid();result uuid; object_type text; begin
 if not public.social_are_friends(u,p_target) then raise exception 'Only friends can message'; end if;
 if p_path is null or p_type not in ('image','video') or split_part(p_path,'/',1)<>u::text or array_length(string_to_array(p_path,'/'),1)<>2 then raise exception 'Invalid media'; end if;
 select metadata->>'mimetype' into object_type from storage.objects where bucket_id='chat-media' and name=p_path;
 if object_type is null or (p_type='image' and object_type not in ('image/jpeg','image/png','image/webp','image/gif')) or (p_type='video' and object_type not in ('video/mp4','video/webm','video/quicktime')) then raise exception 'Unsupported media'; end if;
 insert into public.social_messages(sender,receiver,body,media_path,media_type) values(u,p_target,case when p_type='image' then 'Photo' else 'Video' end,p_path,p_type) returning id into result;return result;
end $$;
revoke all on function public.social_send_media(uuid,text,text) from public;
grant execute on function public.social_send_media(uuid,text,text) to authenticated;
