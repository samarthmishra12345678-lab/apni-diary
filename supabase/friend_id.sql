create sequence public.social_friend_id_seq as bigint start with 100000000000 minvalue 100000000000 maxvalue 999999999999 no cycle;
revoke all on sequence public.social_friend_id_seq from public, anon, authenticated;
alter table public.social_profiles add column friend_id text default nextval('public.social_friend_id_seq'::regclass)::text;
update public.social_profiles set friend_id=nextval('public.social_friend_id_seq'::regclass)::text where friend_id is null;
alter table public.social_profiles alter column friend_id set not null, add constraint social_profiles_friend_id_format check(friend_id ~ '^[0-9]{12}$'), add constraint social_profiles_friend_id_unique unique(friend_id);
