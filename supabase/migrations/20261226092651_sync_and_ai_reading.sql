-- 使わないまま空だった最初の表を、同期用の1つの表に置きかえる
drop table public.actual_sessions;
drop table public.plan_blocks;

-- ログインした人の端末どうしで同じ中身にするための置き場。中身の形はアプリの SyncRecords.swift が決める。
create sequence public.sync_seq;
create table public.sync_records (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  kind text not null check (kind in ('plan', 'repeat', 'goal', 'note', 'labels', 'prefs')),
  id text not null check (length(id) between 1 and 64),
  data jsonb not null check (octet_length(data::text) <= 100000),
  updated_ms bigint not null,
  -- 変わるたびに大きくなる番号。端末は「この番号より後」だけを受け取る。
  seq bigint not null default nextval('public.sync_seq'),
  primary key (user_id, kind, id)
);
create index sync_records_user_seq_idx on public.sync_records (user_id, seq);

alter table public.sync_records enable row level security;
revoke all on public.sync_records from anon, authenticated;
grant select, insert, update on public.sync_records to authenticated;
revoke all on sequence public.sync_seq from anon, authenticated;
grant usage on sequence public.sync_seq to authenticated;
create policy "own rows" on public.sync_records for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

-- 自分の変更を送り、p_since より後の変更を受け取る。新しい方を残す。
create function public.sync_exchange(p_since bigint, p_records jsonb) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
  me uuid := auth.uid();
  latest bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint + 60000;
  found_rows jsonb;
  last_seq bigint;
  row_count integer;
begin
  if me is null then raise exception 'not signed in' using errcode = '28000'; end if;
  if jsonb_typeof(p_records) <> 'array' or jsonb_array_length(p_records) > 500 then raise exception 'bad records'; end if;
  -- 同じ人の2台が同時に送っても、番号の順に受け取れるように1台ずつ通す
  perform pg_advisory_xact_lock(hashtextextended(me::text, 0));
  insert into public.sync_records as old (user_id, kind, id, data, updated_ms)
  select distinct on (r ->> 'kind', r ->> 'id') me, r ->> 'kind', r ->> 'id', r -> 'data', least((r ->> 'updated')::bigint, latest)
  from jsonb_array_elements(p_records) as r
  where jsonb_typeof(r -> 'data') = 'object' and octet_length((r -> 'data')::text) <= 100000
  order by r ->> 'kind', r ->> 'id', (r ->> 'updated')::bigint desc
  on conflict (user_id, kind, id) do update
    set data = excluded.data, updated_ms = excluded.updated_ms, seq = nextval('public.sync_seq')
    where excluded.updated_ms > old.updated_ms;
  select coalesce(jsonb_agg(jsonb_build_object('kind', x.kind, 'id', x.id, 'updated', x.updated_ms, 'data', x.data) order by x.seq), '[]'::jsonb),
         coalesce(max(x.seq), p_since), count(*)
    into found_rows, last_seq, row_count
  from (select * from public.sync_records s where s.user_id = me and s.seq > p_since order by s.seq limit 500) as x;
  return jsonb_build_object('records', found_rows, 'cursor', last_seq, 'more', row_count = 500);
end $$;
revoke execute on function public.sync_exchange(bigint, jsonb) from public, anon;
grant execute on function public.sync_exchange(bigint, jsonb) to authenticated;

-- 「AIが読めるようにする」をオンにした人だけの、予定と記録の写し。オフにするとすぐ消える。
create table public.connector_snapshots (
  connector_id uuid primary key references public.connectors (id) on delete cascade,
  data jsonb not null,
  updated_at timestamptz not null default now()
);
alter table public.connector_snapshots enable row level security;
revoke all on public.connector_snapshots from anon, authenticated;
grant select, insert, update, delete on public.connector_snapshots to service_role;
