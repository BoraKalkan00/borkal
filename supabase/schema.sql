-- Borkal Yol Panosu — test sürümü şeması
-- Herkese açık (publishable) anahtarla çalışır; güvenlik RLS ve sütun yetkileriyle sağlanır.

create table if not exists public.requests (
  id text primary key check (id ~ '^[a-z0-9]{6,12}$'),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null check (expires_at < now() + interval '15 days'),
  data jsonb not null check (pg_column_size(data) < 3000),
  status text not null default 'open' check (status in ('open','match','cancel')),
  phone text check (phone is null or phone ~ '^[0-9]{11,15}$'),
  owner_token text not null check (length(owner_token) between 16 and 64)
);
create index if not exists requests_open_idx on public.requests (status, expires_at);

create table if not exists public.events (
  id bigserial primary key,
  at timestamptz not null default now(),
  kind text not null check (kind in ('create','share','open_link','take','match','cancel')),
  req_id text check (req_id is null or length(req_id) <= 12)
);

alter table public.requests enable row level security;
alter table public.events enable row level security;

-- Yetkiler: anon sadece izin verilen sütunları görebilir; telefon ve sahip anahtarı görünmez.
revoke all on public.requests from anon, authenticated;
revoke all on public.events from anon, authenticated;
grant select (id, created_at, expires_at, data, status) on public.requests to anon, authenticated;
grant insert (id, expires_at, data, phone, owner_token) on public.requests to anon, authenticated;
grant insert (kind, req_id) on public.events to anon, authenticated;
grant usage, select on sequence public.events_id_seq to anon, authenticated;

drop policy if exists "herkes okur" on public.requests;
create policy "herkes okur" on public.requests for select to anon, authenticated using (true);
drop policy if exists "herkes açık talep ekler" on public.requests;
create policy "herkes açık talep ekler" on public.requests for insert to anon, authenticated with check (status = 'open');
drop policy if exists "olay ekle" on public.events;
create policy "olay ekle" on public.events for insert to anon, authenticated with check (true);

-- Eski talepleri temizle: süresi 1 günden fazla geçmiş talepler (telefon numaralarıyla birlikte) silinir.
create or replace function public.purge_old() returns trigger language plpgsql security definer set search_path = public as $$
begin
  delete from public.requests where expires_at < now() - interval '1 day';
  return new;
end $$;
drop trigger if exists purge_old_t on public.requests;
create trigger purge_old_t after insert on public.requests for each statement execute function public.purge_old();

-- Talep sahibi durumunu değiştirir (sadece doğru sahip anahtarıyla).
create or replace function public.set_status(p_id text, p_token text, p_status text) returns boolean
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if p_status not in ('open','match','cancel') then return false; end if;
  update public.requests set status = p_status where id = p_id and owner_token = p_token;
  get diagnostics n = row_count;
  if n > 0 and p_status in ('match','cancel') then insert into public.events(kind, req_id) values (p_status, p_id); end if;
  return n > 0;
end $$;

-- Sürücü "Alırım" dediğinde: sadece açık ve süresi geçmemiş talebin numarası, tek tek verilir ve sayılır.
create or replace function public.get_contact(p_id text) returns text
language plpgsql security definer set search_path = public as $$
declare ph text;
begin
  select phone into ph from public.requests where id = p_id and status = 'open' and expires_at > now();
  if found then insert into public.events(kind, req_id) values ('take', p_id); end if;
  return ph;
end $$;

-- Test istatistikleri (kişisel veri içermez).
create or replace function public.stats(p_days int default 14) returns table(day date, kind text, n bigint)
language sql security definer set search_path = public as $$
  select (at at time zone 'Europe/Istanbul')::date, kind, count(*) from public.events
  where at > now() - make_interval(days => least(greatest(p_days,1),90))
  group by 1, 2 order by 1 desc, 2;
$$;

revoke all on function public.set_status(text,text,text) from public;
revoke all on function public.get_contact(text) from public;
revoke all on function public.stats(int) from public;
revoke all on function public.purge_old() from public, anon, authenticated;
grant execute on function public.set_status(text,text,text) to anon, authenticated;
grant execute on function public.get_contact(text) to anon, authenticated;
grant execute on function public.stats(int) to anon, authenticated;
