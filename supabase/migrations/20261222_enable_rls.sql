-- Calcula Fácil — correção do alerta Supabase rls_disabled_in_public (22/12/2026)
-- Habilita RLS nas 5 tabelas usadas pelo app e cria policies mínimas
-- conforme o uso real em src/App.jsx. Idempotente: pode rodar de novo.
--
-- Uso mapeado no código:
--   profiles      : usuário lê/atualiza o próprio perfil; admin lê/atualiza todos
--   reemissoes    : equipe lê histórico da própria empresa; insere como si mesmo;
--                   exclui o próprio registro (admin exclui qualquer um)
--   configuracoes : leitura por usuário logado; escrita só admin
--   aeroportos    : leitura pública (app carrega antes do login); escrita só admin
--   pagamentos    : admin lê/insere; usuário lê só os próprios
--
-- Admin = profiles.role = 'admin' OU e-mail do dono (mesma regra do App.jsx).

create or replace function public.is_admin()
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select coalesce(
    (select p.role = 'admin' from public.profiles p where p.id = auth.uid()),
    false
  ) or coalesce(auth.jwt() ->> 'email', '') = 'geraldofor@gmail.com';
$$;

-- ---------- profiles ----------
alter table public.profiles enable row level security;
drop policy if exists "profiles_select_own_or_admin" on public.profiles;
create policy "profiles_select_own_or_admin" on public.profiles
  for select to authenticated
  using (id = auth.uid() or public.is_admin());
drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own" on public.profiles
  for insert to authenticated
  with check (id = auth.uid() or public.is_admin());
drop policy if exists "profiles_update_own_or_admin" on public.profiles;
create policy "profiles_update_own_or_admin" on public.profiles
  for update to authenticated
  using (id = auth.uid() or public.is_admin())
  with check (id = auth.uid() or public.is_admin());

-- Impede usuário comum de se promover (plan/role/blocked/paid_until/seats)
create or replace function public.protect_profile_fields()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    -- exceção: o próprio usuário pode pedir upgrade (botão "já paguei")
    if new.plan is distinct from old.plan and new.plan <> 'pending_pro' then
      new.plan := old.plan;
    end if;
    new.role := old.role;
    new.blocked := old.blocked;
    new.paid_until := old.paid_until;
    new.seats := old.seats;
  end if;
  return new;
end;
$$;
drop trigger if exists protect_profile_fields on public.profiles;
create trigger protect_profile_fields
  before update on public.profiles
  for each row execute function public.protect_profile_fields();

-- ---------- reemissoes ----------
alter table public.reemissoes enable row level security;
drop policy if exists "reemissoes_select_team" on public.reemissoes;
create policy "reemissoes_select_team" on public.reemissoes
  for select to authenticated
  using (
    public.is_admin()
    or created_by = auth.uid()
    or company = (select p.company from public.profiles p where p.id = auth.uid())
  );
drop policy if exists "reemissoes_insert_own" on public.reemissoes;
create policy "reemissoes_insert_own" on public.reemissoes
  for insert to authenticated
  with check (created_by = auth.uid());
drop policy if exists "reemissoes_delete_own_or_admin" on public.reemissoes;
create policy "reemissoes_delete_own_or_admin" on public.reemissoes
  for delete to authenticated
  using (created_by = auth.uid() or public.is_admin());

-- ---------- configuracoes ----------
alter table public.configuracoes enable row level security;
drop policy if exists "configuracoes_select_authenticated" on public.configuracoes;
create policy "configuracoes_select_authenticated" on public.configuracoes
  for select to authenticated using (true);
drop policy if exists "configuracoes_write_admin" on public.configuracoes;
create policy "configuracoes_write_admin" on public.configuracoes
  for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- ---------- aeroportos ----------
alter table public.aeroportos enable row level security;
drop policy if exists "aeroportos_select_public" on public.aeroportos;
create policy "aeroportos_select_public" on public.aeroportos
  for select to anon, authenticated using (true);
drop policy if exists "aeroportos_write_admin" on public.aeroportos;
create policy "aeroportos_write_admin" on public.aeroportos
  for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- ---------- pagamentos ----------
alter table public.pagamentos enable row level security;
drop policy if exists "pagamentos_select_own_or_admin" on public.pagamentos;
create policy "pagamentos_select_own_or_admin" on public.pagamentos
  for select to authenticated
  using (user_id = auth.uid() or public.is_admin());
drop policy if exists "pagamentos_insert_admin" on public.pagamentos;
create policy "pagamentos_insert_admin" on public.pagamentos
  for insert to authenticated
  with check (public.is_admin());
