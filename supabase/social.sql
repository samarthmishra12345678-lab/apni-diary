-- Draft only. Do not run on production until multi-user security tests pass.
create table public.social_profiles (
 user_id uuid primary key references auth.users(id) on delete cascade,
 username text not null unique check(username ~ '^[a-z0-9_]{3,24}$'),
 display_name text not null check(char_length(display_name) between 1 and 50),
 bio text not null default '' check(char_length(bio)<=200),
 created_at timestamptz not null default now()
);
create table public.social_requests (
 sender uuid not null references auth.users(id) on delete cascade,
 receiver uuid not null references auth.users(id) on delete cascade,
 created_at timestamptz not null default now(),
 primary key(sender,receiver), check(sender<>receiver)
);
create table public.social_friends (
 user_a uuid not null references auth.users(id) on delete cascade,
 user_b uuid not null references auth.users(id) on delete cascade,
 created_at timestamptz not null default now(),
 primary key(user_a,user_b), check(user_a<user_b)
);
create table public.social_blocks (
 blocker uuid not null references auth.users(id) on delete cascade,
 blocked uuid not null references auth.users(id) on delete cascade,
 created_at timestamptz not null default now(),
 primary key(blocker,blocked), check(blocker<>blocked)
);
create table public.social_messages (
 id uuid primary key default gen_random_uuid(),
 sender uuid not null references auth.users(id) on delete cascade,
 receiver uuid not null references auth.users(id) on delete cascade,
 body text not null check(char_length(trim(body)) between 1 and 4000),
 created_at timestamptz not null default now(),
 edited_at timestamptz,
 check(sender<>receiver)
);
create index social_messages_sender_receiver_time on public.social_messages(sender,receiver,created_at desc);
create table public.social_games (
 id uuid primary key default gen_random_uuid(),
 player_x uuid not null references auth.users(id) on delete cascade,
 player_o uuid not null references auth.users(id) on delete cascade,
 board text not null default '.........' check (board ~ '^[XO.]{9}$'),
 turn uuid references auth.users(id) on delete cascade,
 winner uuid references auth.users(id) on delete cascade,
 status text not null default 'active' check(status in ('active','won','draw')),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(), check(player_x<>player_o)
);
alter table public.social_profiles enable row level security;
alter table public.social_requests enable row level security;
alter table public.social_friends enable row level security;
alter table public.social_blocks enable row level security;
alter table public.social_messages enable row level security;
alter table public.social_games enable row level security;
revoke all on public.social_profiles, public.social_requests, public.social_friends, public.social_blocks, public.social_messages, public.social_games from public, anon, authenticated;
grant select on public.social_profiles, public.social_requests, public.social_friends, public.social_blocks, public.social_messages, public.social_games to authenticated;
create policy social_profiles_read on public.social_profiles for select to authenticated using (true);
create policy social_requests_read on public.social_requests for select to authenticated using (auth.uid() in (sender,receiver));
create policy social_friends_read on public.social_friends for select to authenticated using (auth.uid() in (user_a,user_b));
create policy social_blocks_read on public.social_blocks for select to authenticated using (auth.uid()=blocker);
create policy social_messages_read on public.social_messages for select to authenticated using (auth.uid() in (sender,receiver));
create policy social_games_read on public.social_games for select to authenticated using (auth.uid() in (player_x,player_o));

-- Only functions below perform writes; friendship and block checks run in the database.
create function public.social_are_friends(a uuid,b uuid) returns boolean language sql stable security definer set search_path=pg_catalog,public as $$
 select a is not null and b is not null and exists(select 1 from public.social_friends f where f.user_a=least(a,b) and f.user_b=greatest(a,b)) and not exists(select 1 from public.social_blocks z where (z.blocker=a and z.blocked=b) or (z.blocker=b and z.blocked=a));
$$;
revoke all on function public.social_are_friends(uuid,uuid) from public;
create function public.social_save_profile(p_username text,p_name text,p_bio text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 insert into public.social_profiles(user_id,username,display_name,bio) values(auth.uid(),lower(trim(p_username)),trim(p_name),coalesce(trim(p_bio),''))
 on conflict(user_id) do update set username=excluded.username,display_name=excluded.display_name,bio=excluded.bio;
end $$;
create function public.social_request_friend(p_target uuid) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare u uuid:=auth.uid(); begin
 if u is null or p_target is null or u=p_target or not exists(select 1 from public.social_profiles where user_id=u) or not exists(select 1 from public.social_profiles where user_id=p_target) then raise exception 'Invalid request'; end if;
 if exists(select 1 from public.social_blocks where (blocker=u and blocked=p_target) or (blocker=p_target and blocked=u)) then raise exception 'Unable to send request'; end if;
 if public.social_are_friends(u,p_target) then raise exception 'Already friends'; end if;
 insert into public.social_requests(sender,receiver) values(u,p_target) on conflict do nothing;
end $$;
create function public.social_accept_friend(p_sender uuid) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare u uuid:=auth.uid(); begin
 if u is null or p_sender is null or not exists(select 1 from public.social_requests where sender=p_sender and receiver=u) then raise exception 'Request not found'; end if;
 if exists(select 1 from public.social_blocks where (blocker=u and blocked=p_sender) or (blocker=p_sender and blocked=u)) then raise exception 'Unable to accept request'; end if;
 insert into public.social_friends(user_a,user_b) values(least(u,p_sender),greatest(u,p_sender)) on conflict do nothing;
 delete from public.social_requests where (sender=u and receiver=p_sender) or (sender=p_sender and receiver=u);
end $$;
create function public.social_remove_friend(p_target uuid,p_block boolean default false) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare u uuid:=auth.uid(); begin
 if u is null or p_target is null or u=p_target then raise exception 'Invalid user'; end if;
 if p_block then insert into public.social_blocks(blocker,blocked) values(u,p_target) on conflict do nothing; end if;
 delete from public.social_friends where user_a=least(u,p_target) and user_b=greatest(u,p_target);
 delete from public.social_requests where (sender=u and receiver=p_target) or (sender=p_target and receiver=u);
end $$;
create function public.social_send_message(p_target uuid,p_body text) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare u uuid:=auth.uid(); result uuid; begin
 if not public.social_are_friends(u,p_target) then raise exception 'Only friends can message'; end if;
 insert into public.social_messages(sender,receiver,body) values(u,p_target,trim(p_body)) returning id into result; return result;
end $$;
create function public.social_start_game(p_target uuid) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare u uuid:=auth.uid(); result uuid; begin
 if not public.social_are_friends(u,p_target) then raise exception 'Only friends can play'; end if;
 insert into public.social_games(player_x,player_o,turn) values(u,p_target,u) returning id into result; return result;
end $$;
create function public.social_game_move(p_game uuid,p_cell integer) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare u uuid:=auth.uid(); g public.social_games%rowtype; next_board text; mark text; winner_found boolean; begin
 select * into g from public.social_games where id=p_game for update;
 if not found or u is null or u not in (g.player_x,g.player_o) or not public.social_are_friends(g.player_x,g.player_o) or g.status<>'active' or g.turn<>u or p_cell is null or p_cell<0 or p_cell>8 or substr(g.board,p_cell+1,1)<>'.' then raise exception 'Invalid move'; end if;
 mark:=case when u=g.player_x then 'X' else 'O' end;
 next_board:=overlay(g.board placing mark from p_cell+1 for 1);
 select exists(select 1 from (values (1,2,3),(4,5,6),(7,8,9),(1,4,7),(2,5,8),(3,6,9),(1,5,9),(3,5,7)) as lines(a,b,c) where substr(next_board,a,1)=mark and substr(next_board,b,1)=mark and substr(next_board,c,1)=mark) into winner_found;
 update public.social_games set board=next_board, winner=case when winner_found then u else null end,
 status=case when winner_found then 'won' when position('.' in next_board)=0 then 'draw' else 'active' end,
 turn=case when winner_found or position('.' in next_board)=0 then null when u=g.player_x then g.player_o else g.player_x end,updated_at=now() where id=g.id;
end $$;
revoke all on function public.social_save_profile(text,text,text),public.social_request_friend(uuid),public.social_accept_friend(uuid),public.social_remove_friend(uuid,boolean),public.social_send_message(uuid,text),public.social_start_game(uuid),public.social_game_move(uuid,integer) from public;
grant execute on function public.social_save_profile(text,text,text),public.social_request_friend(uuid),public.social_accept_friend(uuid),public.social_remove_friend(uuid,boolean),public.social_send_message(uuid,text),public.social_start_game(uuid),public.social_game_move(uuid,integer) to authenticated;
create function public.social_reject_friend(p_sender uuid) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
begin if auth.uid() is null then raise exception 'Sign in required'; end if; delete from public.social_requests where sender=p_sender and receiver=auth.uid(); end $$;
create function public.social_unblock(p_target uuid) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
begin if auth.uid() is null then raise exception 'Sign in required'; end if; delete from public.social_blocks where blocker=auth.uid() and blocked=p_target; end $$;
create function public.social_edit_message(p_id uuid,p_body text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 update public.social_messages set body=trim(p_body),edited_at=now() where id=p_id and sender=auth.uid() and public.social_are_friends(sender,receiver);
 if not found then raise exception 'Message unavailable'; end if;
end $$;
create function public.social_delete_message(p_id uuid) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 delete from public.social_messages where id=p_id and sender=auth.uid();
 if not found then raise exception 'Message unavailable'; end if;
end $$;
revoke all on function public.social_reject_friend(uuid),public.social_unblock(uuid),public.social_edit_message(uuid,text),public.social_delete_message(uuid) from public;
grant execute on function public.social_reject_friend(uuid),public.social_unblock(uuid),public.social_edit_message(uuid,text),public.social_delete_message(uuid) to authenticated;
