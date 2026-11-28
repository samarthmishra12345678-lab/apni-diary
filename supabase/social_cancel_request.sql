-- Allow a sender to cancel only their own outgoing request.
create function public.social_cancel_request(p_target uuid) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
begin
 if auth.uid() is null then raise exception 'Login required'; end if;
 delete from public.social_requests where sender=auth.uid() and receiver=p_target;
 if not found then raise exception 'Request not found'; end if;
end $$;
revoke all on function public.social_cancel_request(uuid) from public;
grant execute on function public.social_cancel_request(uuid) to authenticated;
