-- 1人が置ける件数の上限。ふつうに使うと10年分でも届かない。いたずらで場所を使い切られないようにするため。
create function public.limit_sync_records() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if (select count(*) from public.sync_records where user_id = (select auth.uid())) > 50000 then
    raise exception 'too many records' using errcode = '54000';
  end if;
  return null;
end $$;
revoke execute on function public.limit_sync_records() from public, anon, authenticated;
create trigger sync_records_limit after insert on public.sync_records
  for each statement execute function public.limit_sync_records();
