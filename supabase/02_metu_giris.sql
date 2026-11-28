-- Borkal — 2. adım: sadece ODTÜ e-postasıyla giriş yapanlar ilan görür, ilan verir ve numara alır.

-- 1) Sadece @metu.edu.tr adresleri hesap açabilir
create or replace function public.only_metu() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.email is null or lower(new.email) !~ '^[a-z0-9._%+-]+@metu\.edu\.tr$' then
    raise exception 'Sadece @metu.edu.tr adresleri kabul edilir';
  end if;
  return new;
end $$;
drop trigger if exists only_metu_t on auth.users;
create trigger only_metu_t before insert on auth.users for each row execute function public.only_metu();

-- Giriş yapan kullanıcının ODTÜ'lü olup olmadığını kontrol eden yardımcı
create or replace function public.is_metu() returns boolean
language sql stable as $$
  select coalesce(lower(auth.jwt() ->> 'email') like '%@metu.edu.tr', false)
$$;

-- 2) İlan sahibi kaydı
alter table public.requests add column if not exists user_id uuid default auth.uid();
create index if not exists requests_user_idx on public.requests (user_id);

-- 3) Yetkiler: giriş yapmamış kişi (anon) artık ilanları göremez ve ilan veremez
revoke all on public.requests from anon, authenticated;
grant select (id, created_at, expires_at, data, status) on public.requests to authenticated;
grant insert (id, expires_at, data, phone, owner_token) on public.requests to authenticated;

drop policy if exists "herkes okur" on public.requests;
drop policy if exists "herkes açık talep ekler" on public.requests;
drop policy if exists "öğrenciler okur" on public.requests;
drop policy if exists "öğrenciler ekler" on public.requests;
create policy "öğrenciler okur" on public.requests for select to authenticated using (public.is_metu());

-- Kişi başı en fazla 3 açık ilan (spam önlemi)
create or replace function public.open_count(uid uuid) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.requests where user_id = uid and status = 'open' and expires_at > now()
$$;
revoke all on function public.open_count(uuid) from public, anon;
grant execute on function public.open_count(uuid) to authenticated;

create policy "öğrenciler ekler" on public.requests for insert to authenticated
  with check (status = 'open' and user_id = auth.uid() and public.is_metu() and public.open_count(auth.uid()) < 3);

-- 4) Numara ve durum değiştirme sadece giriş yapmış ODTÜ'lüler için
create or replace function public.get_contact(p_id text) returns text
language plpgsql security definer set search_path = public as $$
declare ph text;
begin
  if auth.uid() is null or not public.is_metu() then return null; end if;
  select phone into ph from public.requests where id = p_id and status = 'open' and expires_at > now();
  if found then insert into public.events(kind, req_id) values ('take', p_id); end if;
  return ph;
end $$;
revoke all on function public.get_contact(text) from public, anon;
grant execute on function public.get_contact(text) to authenticated;
revoke all on function public.set_status(text,text,text) from public, anon;
grant execute on function public.set_status(text,text,text) to authenticated;
