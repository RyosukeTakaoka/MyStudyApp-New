-- AIから届いた予定の受付。アプリが受け取ったら消える。秘密の文字は、もとに戻せない形（SHA-256）でだけ持つ。
create table public.connectors (
  id uuid primary key default gen_random_uuid(),
  url_token_hash text not null unique,
  device_key_hash text not null unique,
  time_zone text not null,
  goal_minutes integer not null check (goal_minutes between 0 and 1439),
  created_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now()
);
create index connectors_created_idx on public.connectors (created_at);
create index connectors_last_seen_idx on public.connectors (last_seen_at);

create table public.connector_batches (
  id uuid primary key default gen_random_uuid(),
  connector_id uuid not null references public.connectors (id) on delete cascade,
  plans jsonb not null,
  replaces_days boolean not null default false,
  created_at timestamptz not null default now()
);
create index connector_batches_connector_idx on public.connector_batches (connector_id, created_at);

-- 直接は誰も読めない。Edge Function（service_role）だけが使う。
alter table public.connectors enable row level security;
alter table public.connector_batches enable row level security;
revoke all on public.connectors, public.connector_batches from anon, authenticated;
grant select, insert, update, delete on public.connectors, public.connector_batches to service_role;
