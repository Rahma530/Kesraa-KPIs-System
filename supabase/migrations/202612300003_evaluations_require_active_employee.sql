-- ALREADY APPLIED to Production on 2026-12-30 (manually, via Supabase MCP after
-- review and explicit approval). This file records what was run, for history.
--
-- Closes a gap found while verifying 202612300001/202612300002: the ADMIN
-- branch of every evaluations policy was written as
--   (employees.system_role IN (...) OR jwt.app_metadata.additional_permissions ? 'ADMIN')
-- i.e. an OR, not an AND. That meant a signed-in account carrying the ADMIN
-- flag in Auth app_metadata kept FULL access even if its linked
-- public.employees row had been deleted or disabled (account_enabled = false)
-- -- e.g. an offboarded admin, or a disable toggle used on an admin account,
-- whose Auth-side ADMIN flag was never revoked.
--
-- Rule now enforced, for every role (ADMIN included), no exceptions:
-- no active + enabled public.employees row for auth.uid() => zero access,
-- full stop. This does NOT change what an active ADMIN can see or do --
-- an active unscoped ADMIN still sees/manages every department, including
-- one with no Team Leader currently assigned (a "vacant" department was
-- never gated on another role existing). It only closes the case where the
-- ADMIN'S OWN account is no longer a real, active employee.

begin;

-- "Who am I" lookup now excludes disabled/removed accounts outright. This
-- alone also fixes the TEAM_LEADER path for a disabled TL account (the
-- lookup returns nothing, so no role matches).
create or replace function rls_private.rls_current_employee()
returns table(id text, department_id text, job_title text, system_role text)
language sql
security definer
set search_path = ''
stable
as $$
  select id, department_id, job_title, system_role::text
  from public.employees
  where auth_user_id = auth.uid()
    and account_enabled = true;
$$;

-- Rebuild all 3 evaluations policies with a hard gate at the top:
-- "an active employees row must exist" -- evaluated before the
-- admin-or-team-leader branch, so the JWT-only ADMIN flag can no longer
-- bypass it.

drop policy if exists evaluations_select_scoped on public.evaluations;
drop policy if exists evaluations_restrict_to_scoped_access on public.evaluations;
drop policy if exists evaluations_write_scoped on public.evaluations;

create policy evaluations_select_scoped
  on public.evaluations
  for select
  to authenticated
  using (
    exists (select 1 from rls_private.rls_current_employee())
    and (
      (
        (
          (select system_role from rls_private.rls_current_employee()) in ('ADMIN','HR','CEO','HEAD_TECHNICAL')
          or (auth.jwt() -> 'app_metadata' -> 'additional_permissions') ? 'ADMIN'
        )
        and (
          (auth.jwt() -> 'app_metadata' -> 'additional_permission_scope') is null
          or (select department_id from rls_private.rls_employee_profile(employee_id)) in (
            select jsonb_array_elements_text(
              auth.jwt() -> 'app_metadata' -> 'additional_permission_scope' -> 'departmentIds'
            )
          )
        )
      )
      or (
        (select system_role from rls_private.rls_current_employee()) = 'TEAM_LEADER'
        and employee_id <> (select id from rls_private.rls_current_employee())
        and rls_private.rls_within_team_leader_scope(
          (select department_id from rls_private.rls_current_employee()),
          (select job_title from rls_private.rls_current_employee()),
          (select department_id from rls_private.rls_employee_profile(employee_id)),
          (select job_title from rls_private.rls_employee_profile(employee_id))
        )
      )
    )
  );

create policy evaluations_restrict_to_scoped_access
  on public.evaluations
  as restrictive
  for select
  to authenticated
  using (
    exists (select 1 from rls_private.rls_current_employee())
    and (
      (
        (
          (select system_role from rls_private.rls_current_employee()) in ('ADMIN','HR','CEO','HEAD_TECHNICAL')
          or (auth.jwt() -> 'app_metadata' -> 'additional_permissions') ? 'ADMIN'
        )
        and (
          (auth.jwt() -> 'app_metadata' -> 'additional_permission_scope') is null
          or (select department_id from rls_private.rls_employee_profile(employee_id)) in (
            select jsonb_array_elements_text(
              auth.jwt() -> 'app_metadata' -> 'additional_permission_scope' -> 'departmentIds'
            )
          )
        )
      )
      or (
        (select system_role from rls_private.rls_current_employee()) = 'TEAM_LEADER'
        and employee_id <> (select id from rls_private.rls_current_employee())
        and rls_private.rls_within_team_leader_scope(
          (select department_id from rls_private.rls_current_employee()),
          (select job_title from rls_private.rls_current_employee()),
          (select department_id from rls_private.rls_employee_profile(employee_id)),
          (select job_title from rls_private.rls_employee_profile(employee_id))
        )
      )
    )
  );

create policy evaluations_write_scoped
  on public.evaluations
  for all
  to authenticated
  using (
    exists (select 1 from rls_private.rls_current_employee())
    and employee_id <> (select id from rls_private.rls_current_employee())
    and coalesce((select is_evaluable from rls_private.rls_employee_profile(employee_id)), false)
    and (
      (
        (
          (select system_role from rls_private.rls_current_employee()) in ('ADMIN','HR','CEO','HEAD_TECHNICAL')
          or (auth.jwt() -> 'app_metadata' -> 'additional_permissions') ? 'ADMIN'
        )
        and (
          (auth.jwt() -> 'app_metadata' -> 'additional_permission_scope') is null
          or (select department_id from rls_private.rls_employee_profile(employee_id)) in (
            select jsonb_array_elements_text(
              auth.jwt() -> 'app_metadata' -> 'additional_permission_scope' -> 'departmentIds'
            )
          )
        )
      )
      or (
        (select system_role from rls_private.rls_current_employee()) = 'TEAM_LEADER'
        and rls_private.rls_within_team_leader_scope(
          (select department_id from rls_private.rls_current_employee()),
          (select job_title from rls_private.rls_current_employee()),
          (select department_id from rls_private.rls_employee_profile(employee_id)),
          (select job_title from rls_private.rls_employee_profile(employee_id))
        )
      )
    )
  )
  with check (
    exists (select 1 from rls_private.rls_current_employee())
    and employee_id <> (select id from rls_private.rls_current_employee())
    and coalesce((select is_evaluable from rls_private.rls_employee_profile(employee_id)), false)
    and (
      (
        (
          (select system_role from rls_private.rls_current_employee()) in ('ADMIN','HR','CEO','HEAD_TECHNICAL')
          or (auth.jwt() -> 'app_metadata' -> 'additional_permissions') ? 'ADMIN'
        )
        and (
          (auth.jwt() -> 'app_metadata' -> 'additional_permission_scope') is null
          or (select department_id from rls_private.rls_employee_profile(employee_id)) in (
            select jsonb_array_elements_text(
              auth.jwt() -> 'app_metadata' -> 'additional_permission_scope' -> 'departmentIds'
            )
          )
        )
      )
      or (
        (select system_role from rls_private.rls_current_employee()) = 'TEAM_LEADER'
        and rls_private.rls_within_team_leader_scope(
          (select department_id from rls_private.rls_current_employee()),
          (select job_title from rls_private.rls_current_employee()),
          (select department_id from rls_private.rls_employee_profile(employee_id)),
          (select job_title from rls_private.rls_employee_profile(employee_id))
        )
      )
    )
  );

commit;
