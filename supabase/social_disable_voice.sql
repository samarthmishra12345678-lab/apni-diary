-- Preserve existing audio messages for playback; prevent new audio uploads and sends.
update storage.buckets set allowed_mime_types=array['image/jpeg','image/png','image/webp','image/gif','video/mp4','video/webm','video/quicktime'] where id='chat-media';
create or replace function public.social_send_media(p_target uuid,p_path text,p_type text) returns uuid language plpgsql security definer set search_path=pg_catalog,public,storage as $$
declare u uuid:=auth.uid();result uuid; object_type text; begin
 if not public.social_are_friends(u,p_target) then raise exception 'Only friends can message'; end if;
 if p_path is null or p_type is null or p_type not in ('image','video') or split_part(p_path,'/',1)<>u::text or array_length(string_to_array(p_path,'/'),1)<>2 then raise exception 'Invalid media'; end if;
 select metadata->>'mimetype' into object_type from storage.objects where bucket_id='chat-media' and name=p_path;
 if object_type is null or (p_type='image' and object_type not in ('image/jpeg','image/png','image/webp','image/gif')) or (p_type='video' and object_type not in ('video/mp4','video/webm','video/quicktime')) then raise exception 'Unsupported media'; end if;
 insert into public.social_messages(sender,receiver,body,media_path,media_type) values(u,p_target,case when p_type='image' then 'Photo' else 'Video' end,p_path,p_type) returning id into result;return result;
end $$;
