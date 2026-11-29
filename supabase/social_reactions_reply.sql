alter table public.social_messages add column reply_to uuid references public.social_messages(id) on delete set null;
create table public.social_reactions (
 message_id uuid not null references public.social_messages(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 emoji text not null check (emoji in ('❤️','👍','😂','😮','😢','🔥')),
 primary key(message_id,user_id)
);
alter table public.social_reactions enable row level security;
revoke all on public.social_reactions from public,anon,authenticated;
grant select on public.social_reactions to authenticated;
create policy social_reactions_read on public.social_reactions for select to authenticated using (exists(select 1 from public.social_messages m where m.id=message_id and auth.uid() in (m.sender,m.receiver)));
create function public.social_react(p_message uuid,p_emoji text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare m public.social_messages%rowtype; u uuid:=auth.uid(); begin
 select * into m from public.social_messages where id=p_message;
 if not found or u is null or u not in (m.sender,m.receiver) or not public.social_are_friends(m.sender,m.receiver) then raise exception 'Cannot react to this message'; end if;
 if p_emoji is null then delete from public.social_reactions where message_id=p_message and user_id=u; return; end if;
 if p_emoji not in ('❤️','👍','😂','😮','😢','🔥') then raise exception 'Invalid reaction'; end if;
 insert into public.social_reactions(message_id,user_id,emoji) values(p_message,u,p_emoji) on conflict(message_id,user_id) do update set emoji=excluded.emoji;
end $$;
create function public.social_send_reply(p_target uuid,p_body text,p_reply uuid) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare u uuid:=auth.uid(); result uuid; begin
 if not public.social_are_friends(u,p_target) then raise exception 'Only friends can message'; end if;
 if not exists(select 1 from public.social_messages where id=p_reply and ((sender=u and receiver=p_target) or (sender=p_target and receiver=u))) then raise exception 'Original message not found'; end if;
 insert into public.social_messages(sender,receiver,body,reply_to) values(u,p_target,trim(p_body),p_reply) returning id into result; return result;
end $$;
revoke all on function public.social_react(uuid,text),public.social_send_reply(uuid,text,uuid) from public;
grant execute on function public.social_react(uuid,text),public.social_send_reply(uuid,text,uuid) to authenticated;
