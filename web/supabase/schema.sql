-- World-event stock for じぶん年表.
-- Run this in the Supabase SQL editor (or `supabase db push`).
-- RLS is enabled with no policies, so only the service-role key (server side) can access the tables.

create extension if not exists pgcrypto;

create table if not exists collection_runs (
  id uuid primary key default gen_random_uuid(),
  year int not null,
  genre text not null,
  scope text not null check (scope in ('domestic', 'international')),
  trigger text not null check (trigger in ('manual', 'scheduled')),
  status text not null default 'running' check (status in ('running', 'succeeded', 'failed')),
  model text,
  inserted_count int not null default 0,
  skipped_count int not null default 0,
  input_tokens int,
  output_tokens int,
  web_search_requests int,
  error text,
  started_at timestamptz not null default now(),
  finished_at timestamptz
);

-- Added later: prompt-cache token counts (input_tokens is the uncached part only).
alter table collection_runs add column if not exists cache_creation_tokens int;
alter table collection_runs add column if not exists cache_read_tokens int;

create index if not exists collection_runs_target_idx on collection_runs (year, genre, scope, started_at desc);

create table if not exists world_events (
  id uuid primary key default gen_random_uuid(),
  year int not null check (year between 1800 and 2100),
  month int check (month between 1 and 12),
  day int check (day between 1 and 31),
  scope text not null check (scope in ('domestic', 'international')),
  genres text[] not null default '{}',
  title text not null,
  summary text not null default '',
  source_urls text[] not null default '{}',
  -- Tags (自動タグ): people / regions / countries / cities / keywords
  people text[] not null default '{}',
  regions text[] not null default '{}',
  countries text[] not null default '{}',
  cities text[] not null default '{}',
  keywords text[] not null default '{}',
  -- draft: collected, not yet reviewed / published: delivered to the app / hidden: reviewed, not delivered
  status text not null default 'draft' check (status in ('draft', 'published', 'hidden')),
  origin text not null default 'ai' check (origin in ('ai', 'manual', 'legacy')),
  collection_run_id uuid references collection_runs (id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Added later: representative image (URL only; the image is loaded by the app from there).
-- image_source_url = page the image was taken from (for the credit link).
-- image_checked_at = when the automatic lookup last ran (set even when nothing was found).
alter table world_events add column if not exists image_url text;
alter table world_events add column if not exists image_source_url text;
alter table world_events add column if not exists image_checked_at timestamptz;

create index if not exists world_events_year_idx on world_events (year);
create index if not exists world_events_status_idx on world_events (status);
create index if not exists world_events_genres_idx on world_events using gin (genres);

create or replace function set_updated_at() returns trigger as $$
begin
  new.updated_at = now();
  return new;
end;
$$ language plpgsql;

drop trigger if exists world_events_updated_at on world_events;
create trigger world_events_updated_at
  before update on world_events
  for each row execute function set_updated_at();

-- Collector settings (single row, edited on the admin "収集設定" page).
create table if not exists collector_settings (
  id int primary key default 1 check (id = 1),
  model text not null default 'claude-opus-5-5',
  max_events_per_run int not null default 8 check (max_events_per_run between 1 and 20),
  max_searches int not null default 8 check (max_searches between 1 and 20),
  runs_per_day int not null default 4 check (runs_per_day between 0 and 100),
  monthly_budget_jpy int not null default 3000 check (monthly_budget_jpy >= 0),
  usd_jpy_rate numeric not null default 150 check (usd_jpy_rate > 0),
  from_year int not null default 1946,
  to_year int,
  genres text[] not null default '{}',
  scopes text[] not null default '{domestic,international}',
  refresh_days int not null default 30 check (refresh_days >= 1),
  updated_at timestamptz not null default now()
);
alter table collector_settings add column if not exists prompt_cache boolean not null default true;
-- Claude API credit balance as read in the Console (the API has no balance endpoint).
alter table collector_settings add column if not exists credit_balance_usd numeric;
alter table collector_settings add column if not exists credit_balance_at timestamptz;
insert into collector_settings (id) values (1) on conflict (id) do nothing;

alter table world_events enable row level security;
alter table collection_runs enable row level security;
alter table collector_settings enable row level security;

-- Data API access: only the server (service_role) may use these tables. Explicit grants make this
-- work whether or not "Grant API access to new tables automatically" was enabled for the project.
grant usage on schema public to service_role;
grant select, insert, update, delete on table world_events, collection_runs, collector_settings to service_role;
revoke all on table world_events, collection_runs, collector_settings from anon, authenticated;

-- ---- 収集指示 (instruction-based collection jobs) ----
-- A job is a free-text instruction ("1960〜2026年の年間ヒットチャート上位の曲") over a year range.
-- It is split into one run per (year, scope) and worked through by the daily scheduled collection,
-- newest year first, ahead of the regular genre sweep, until every unit has succeeded.
create table if not exists collection_jobs (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  instruction text not null,
  from_year int not null check (from_year between 1800 and 2100),
  to_year int not null check (to_year between 1800 and 2100),
  scopes text[] not null default '{domestic,international}',
  -- Genres the found events are tagged with (first = main genre).
  genres text[] not null,
  max_events_per_year int not null default 10 check (max_events_per_year between 1 and 20),
  status text not null default 'active' check (status in ('active', 'paused', 'completed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  completed_at timestamptz,
  check (from_year <= to_year)
);
alter table collection_runs add column if not exists job_id uuid references collection_jobs (id) on delete set null;
create index if not exists collection_runs_job_idx on collection_runs (job_id, year, scope);

alter table collection_jobs enable row level security;
grant select, insert, update, delete on table collection_jobs to service_role;
revoke all on table collection_jobs from anon, authenticated;
