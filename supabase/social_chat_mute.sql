create table public.social_chat_mutes (
 user_id uuid not null references auth.users(id) on delete cascade,
 peer_id uuid not null references auth.users(id) on delete cascade,
 primary key(user_id,peer_id), check(user_id<>peer_id)
);
alter table public.social_chat_mutes enable row level security;
revoke all on public.social_chat_mutes from public,anon,authenticated;
grant select on public.social_chat_mutes to authenticated;
create policy social_chat_mutes_own on public.social_chat_mutes for select to authenticated using (user_id=auth.uid());
create function public.social_set_chat_mute(p_peer uuid,p_muted boolean) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare u uuid:=auth.uid(); begin
 if u is null or p_peer is null or p_muted is null or not public.social_are_friends(u,p_peer) then raise exception 'Only friends can be muted'; end if;
 if p_muted then insert into public.social_chat_mutes(user_id,peer_id) values(u,p_peer) on conflict do nothing;
 else delete from public.social_chat_mutes where user_id=u and peer_id=p_peer; end if;
end $$;
revoke all on function public.social_set_chat_mute(uuid,boolean) from public;
grant execute on function public.social_set_chat_mute(uuid,boolean) to authenticated;
