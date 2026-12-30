-- ALREADY APPLIED to Production on 2026-12-30 (manually, via Supabase MCP after
-- review and explicit approval). This file records what was run, for history.
--
-- Hardens public.evaluations RLS: replaces the fully-open legacy policies
-- ("Allow all read to evaluations", "Allow all inserts to evaluations",
-- "Allow anon select evaluations", "Allow anon insert evaluations" -- all with
-- qual/with_check = true for role public/anon, confirmed live via pg_policies
-- before this migration) with real auth.uid()-based, department/role-scoped
-- policies mirroring src/auth/authorization.ts, src/context/AuthContext.tsx
-- (canEvaluateEmployee, canViewEvaluation) and src/utils/departmentNames.ts
-- (isWithinTeamLeaderScope, getSalesTrack, isEvaluableEmployee).
--
-- Confirmed before writing this migration:
-- * No EMPLOYEE-role account has ever signed in (account_enabled/auth_user_id
--   checked against the live public.employees table) -- evaluatees never view
--   their own evaluation through this app, so no "employee reads own row"
--   policy branch exists on purpose.
-- * A Team Leader must never see or edit their own evaluation, under any
--   status -- confirmed both by business rule and by the existing code comment
--   in AuthContext.tsx's canViewEvaluation ("a team leader never sees their
--   own evaluation -- that is management's call").
-- * A department-scoped administrator (via Auth app_metadata.
--   additional_permission_scope) must be fully walled off from any department
--   outside their scope, for both read AND write.
-- * The Sales/TeleSales hierarchy (Sales Manager + Head Of Sales see the whole
--   dept-sales department across both tracks; Head Of Tele-Sales is limited to
--   the TeleSales track only) is included in full, not deferred -- this is the
--   exact rule already implemented in isWithinTeamLeaderScope().
--
-- NOTE: public.evaluations has no department_id column of its own (only a free
-- text `department` name and a `departmentId` buried inside the `details`
-- JSONB blob, neither trustworthy for a security policy). This migration
-- derives the evaluated employee's department/role by joining to
-- public.employees via evaluations.employee_id instead.

begin;

do $preflight$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'employees'
      and column_name in ('id', 'department_id', 'job_title', 'system_role', 'auth_user_id')
    having count(*) = 5
  ) then
    raise exception 'public.employees is missing one of: id, department_id, job_title, system_role, auth_user_id';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'evaluations' and column_name = 'employee_id'
  ) then
    raise exception 'public.evaluations.employee_id is missing';
  end if;
end
$preflight$;

-- ---------------------------------------------------------------------------
-- Helper functions (SECURITY DEFINER, minimal column exposure only).
-- Needed because: (a) the acting user's own department/job-title come from
-- public.employees, which is itself RLS-restricted to "own row only" (see
-- 202610190001_employee_management_contract.sql), and (b) looking up the
-- TARGET employee's department/job-title would otherwise be blocked by that
-- same employees RLS. Superseded by 202612300002 (moved to a private schema
-- after the Supabase security advisor flagged these as directly callable via
-- PostgREST RPC) -- kept here only so this file matches exactly what ran.
-- ---------------------------------------------------------------------------

create or replace function public.rls_current_employee()
returns table(id text, department_id text, job_title text, system_role text)
language sql
security definer
set search_path = ''
stable
as $$
  select id, department_id, job_title, system_role::text
  from public.employees
  where auth_user_id = auth.uid();
$$;
revoke all on function public.rls_current_employee() from public, anon;
grant execute on function public.rls_current_employee() to authenticated;

create or replace function public.rls_employee_profile(p_employee_id text)
returns table(department_id text, job_title text, system_role text, is_evaluable boolean)
language sql
security definer
set search_path = ''
stable
as $$
  select
    department_id,
    job_title,
    system_role::text,
    (department_id is distinct from 'dept-mg' and system_role::text not in ('ADMIN', 'HR', 'CEO'))
  from public.employees
  where id = p_employee_id;
$$;
revoke all on function public.rls_employee_profile(text) from public, anon;
grant execute on function public.rls_employee_profile(text) to authenticated;

-- Mirrors getSalesTrack() in src/utils/departmentNames.ts exactly.
create or replace function public.rls_sales_track(p_job_title text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_job_title ~* 'tele[[:space:]-]*sales' then 'TeleSales'
    when p_job_title ~* 'sales' then 'Sales'
    else null
  end;
$$;

-- Mirrors isWithinTeamLeaderScope() in src/utils/departmentNames.ts exactly,
-- including the Sales Manager carve-out and the Sales-track-sees-everyone rule.
create or replace function public.rls_within_team_leader_scope(
  p_actor_department_id text,
  p_actor_job_title text,
  p_target_department_id text,
  p_target_job_title text
)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case
    when p_target_department_id is distinct from p_actor_department_id then false
    when p_actor_department_id is distinct from 'dept-sales' then true
    when p_target_job_title ~* 'sales[[:space:]]*manager' then false
    when public.rls_sales_track(p_actor_job_title) = 'Sales' then true
    else public.rls_sales_track(p_actor_job_title) is not distinct from public.rls_sales_track(p_target_job_title)
  end;
$$;

-- ---------------------------------------------------------------------------
-- Drop every known legacy policy (confirmed live via pg_policies before this
-- migration), then lock down table-level privileges, then rebuild from scratch.
-- ---------------------------------------------------------------------------

drop policy if exists "Allow all read to evaluations" on public.evaluations;
drop policy if exists "Allow all inserts to evaluations" on public.evaluations;
drop policy if exists "Allow anon select evaluations" on public.evaluations;
drop policy if exists "Allow anon insert evaluations" on public.evaluations;

revoke all on table public.evaluations from public, anon;
revoke all on table public.evaluations from authenticated;
grant select, insert, update on table public.evaluations to authenticated;
-- No delete grant: this app never deletes evaluations from the browser.

alter table public.evaluations enable row level security;

drop policy if exists evaluations_select_scoped on public.evaluations;
drop policy if exists evaluations_restrict_to_scoped_access on public.evaluations;
drop policy if exists evaluations_write_scoped on public.evaluations;

-- SELECT (permissive): department/scope-aware admins, or a Team Leader within
-- their own (track-aware, inside dept-sales) scope, excluding their own row.
create policy evaluations_select_scoped
  on public.evaluations
  for select
  to authenticated
  using (
    (
      (
        (select system_role from public.rls_current_employee()) in ('ADMIN', 'HR', 'CEO', 'HEAD_TECHNICAL')
        or (auth.jwt() -> 'app_metadata' -> 'additional_permissions') ? 'ADMIN'
      )
      and (
        (auth.jwt() -> 'app_metadata' -> 'additional_permission_scope') is null
        or (select department_id from public.rls_employee_profile(employee_id)) in (
          select jsonb_array_elements_text(
            auth.jwt() -> 'app_metadata' -> 'additional_permission_scope' -> 'departmentIds'
          )
        )
      )
    )
    or (
      (select system_role from public.rls_current_employee()) = 'TEAM_LEADER'
      and employee_id <> (select id from public.rls_current_employee())
      and public.rls_within_team_leader_scope(
        (select department_id from public.rls_current_employee()),
        (select job_title from public.rls_current_employee()),
        (select department_id from public.rls_employee_profile(employee_id)),
        (select job_title from public.rls_employee_profile(employee_id))
      )
    )
  );

-- Restrictive layer (same body): ANDed with every permissive SELECT policy,
-- so no leftover/legacy permissive policy can widen access beyond this.
create policy evaluations_restrict_to_scoped_access
  on public.evaluations
  as restrictive
  for select
  to authenticated
  using (
    (
      (
        (select system_role from public.rls_current_employee()) in ('ADMIN', 'HR', 'CEO', 'HEAD_TECHNICAL')
        or (auth.jwt() -> 'app_metadata' -> 'additional_permissions') ? 'ADMIN'
      )
      and (
        (auth.jwt() -> 'app_metadata' -> 'additional_permission_scope') is null
        or (select department_id from public.rls_employee_profile(employee_id)) in (
          select jsonb_array_elements_text(
            auth.jwt() -> 'app_metadata' -> 'additional_permission_scope' -> 'departmentIds'
          )
        )
      )
    )
    or (
      (select system_role from public.rls_current_employee()) = 'TEAM_LEADER'
      and employee_id <> (select id from public.rls_current_employee())
      and public.rls_within_team_leader_scope(
        (select department_id from public.rls_current_employee()),
        (select job_title from public.rls_current_employee()),
        (select department_id from public.rls_employee_profile(employee_id)),
        (select job_title from public.rls_employee_profile(employee_id))
      )
    )
  );

-- INSERT + UPDATE (permissive): same authority, plus self-evaluation is
-- forbidden for everyone, plus the target must be evaluable at all (mirrors
-- isEvaluableEmployee: not Managerial, not ADMIN/HR/CEO).
create policy evaluations_write_scoped
  on public.evaluations
  for all
  to authenticated
  using (
    employee_id <> (select id from public.rls_current_employee())
    and coalesce((select is_evaluable from public.rls_employee_profile(employee_id)), false)
    and (
      (
        (
          (select system_role from public.rls_current_employee()) in ('ADMIN', 'HR', 'CEO', 'HEAD_TECHNICAL')
          or (auth.jwt() -> 'app_metadata' -> 'additional_permissions') ? 'ADMIN'
        )
        and (
          (auth.jwt() -> 'app_metadata' -> 'additional_permission_scope') is null
          or (select department_id from public.rls_employee_profile(employee_id)) in (
            select jsonb_array_elements_text(
              auth.jwt() -> 'app_metadata' -> 'additional_permission_scope' -> 'departmentIds'
            )
          )
        )
      )
      or (
        (select system_role from public.rls_current_employee()) = 'TEAM_LEADER'
        and public.rls_within_team_leader_scope(
          (select department_id from public.rls_current_employee()),
          (select job_title from public.rls_current_employee()),
          (select department_id from public.rls_employee_profile(employee_id)),
          (select job_title from public.rls_employee_profile(employee_id))
        )
      )
    )
  )
  with check (
    employee_id <> (select id from public.rls_current_employee())
    and coalesce((select is_evaluable from public.rls_employee_profile(employee_id)), false)
    and (
      (
        (
          (select system_role from public.rls_current_employee()) in ('ADMIN', 'HR', 'CEO', 'HEAD_TECHNICAL')
          or (auth.jwt() -> 'app_metadata' -> 'additional_permissions') ? 'ADMIN'
        )
        and (
          (auth.jwt() -> 'app_metadata' -> 'additional_permission_scope') is null
          or (select department_id from public.rls_employee_profile(employee_id)) in (
            select jsonb_array_elements_text(
              auth.jwt() -> 'app_metadata' -> 'additional_permission_scope' -> 'departmentIds'
            )
          )
        )
      )
      or (
        (select system_role from public.rls_current_employee()) = 'TEAM_LEADER'
        and public.rls_within_team_leader_scope(
          (select department_id from public.rls_current_employee()),
          (select job_title from public.rls_current_employee()),
          (select department_id from public.rls_employee_profile(employee_id)),
          (select job_title from public.rls_employee_profile(employee_id))
        )
      )
    )
  );

commit;
