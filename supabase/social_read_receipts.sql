alter table public.social_messages add column read_at timestamptz;
create index social_messages_unread_receiver on public.social_messages(receiver,sender) where read_at is null;
create function public.social_mark_read(p_peer uuid,p_message_ids uuid[]) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare u uuid:=auth.uid(); begin
 if u is null or p_peer is null or not public.social_are_friends(u,p_peer) then raise exception 'Invalid chat'; end if;
 if cardinality(p_message_ids)>100 then raise exception 'Too many messages'; end if;
 update public.social_messages set read_at=now() where receiver=u and sender=p_peer and read_at is null and id=any(p_message_ids);
end $$;
create function public.social_unread_counts() returns table(peer uuid,unread bigint) language sql stable security definer set search_path=pg_catalog,public as $$
 select sender,count(*) from public.social_messages where receiver=auth.uid() and read_at is null and public.social_are_friends(sender,receiver) group by sender;
$$;
revoke all on function public.social_mark_read(uuid,uuid[]),public.social_unread_counts() from public;
grant execute on function public.social_mark_read(uuid,uuid[]),public.social_unread_counts() to authenticated;
