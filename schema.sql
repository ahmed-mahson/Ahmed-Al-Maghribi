-- ============================================================
--  Al-Maghribi Office — FULL SCHEMA FOR NEON
--  Paste ONCE in Neon SQL Editor, in this order
--  01 init -> 12 invoice_number_per_client
-- ============================================================

create extension if not exists pgcrypto;

do $$ begin create type public.user_role as enum ('client','lawyer','assistant','admin'); exception when duplicate_object then null; end $$;
do $$ begin create type public.user_status as enum ('pending','approved','rejected'); exception when duplicate_object then null; end $$;
do $$ begin create type public.case_type as enum ('commercial','civil','criminal','family','labor','administrative','other'); exception when duplicate_object then null; end $$;
do $$ begin create type public.case_status as enum ('active','pending','on_hold','closed','appealed','archived'); exception when duplicate_object then null; end $$;
do $$ begin create type public.hearing_status as enum ('scheduled','completed','postponed','cancelled'); exception when duplicate_object then null; end $$;
do $$ begin create type public.document_category as enum ('power_of_attorney','contract','memo','notice','judgment','evidence','invoice','other'); exception when duplicate_object then null; end $$;
do $$ begin create type public.consultation_mode as enum ('in_person','video','written','phone'); exception when duplicate_object then null; end $$;
do $$ begin create type public.consultation_status as enum ('requested','confirmed','completed','cancelled'); exception when duplicate_object then null; end $$;
do $$ begin create type public.invoice_status as enum ('unpaid','partial','paid','overdue','cancelled'); exception when duplicate_object then null; end $$;

-- Neon replacement for auth.users
create table if not exists public.users (
  id uuid primary key default gen_random_uuid(),
  email text not null unique,
  encrypted_password text not null,
  phone text,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.profiles (
  id uuid primary key references public.users(id) on delete cascade,
  full_name text not null default '',
  email text, phone text, username text,
  national_id text, address text, avatar_url text,
  role public.user_role not null default 'client',
  status public.user_status not null default 'pending',
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz, rejection_reason text,
  client_code text, notes text,
  permissions jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists profiles_username_key on public.profiles (lower(username)) where username is not null;
create unique index if not exists profiles_phone_unique on public.profiles (phone) where phone is not null;

create table if not exists public.cases (
  id uuid primary key default gen_random_uuid(),
  client_id uuid references public.profiles(id) on delete set null,
  title text not null default '',
  case_type public.case_type not null default 'other',
  status public.case_status not null default 'active',
  plaintiff text, defendant text, description text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.case_parties (id uuid primary key default gen_random_uuid(), case_id uuid references public.cases(id) on delete cascade, name text not null default '', role text, created_at timestamptz not null default now());
create table if not exists public.hearings (id uuid primary key default gen_random_uuid(), case_id uuid references public.cases(id) on delete cascade, hearing_date timestamptz, status public.hearing_status not null default 'scheduled', notes text, created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table if not exists public.documents (id uuid primary key default gen_random_uuid(), owner_id uuid references public.profiles(id) on delete set null, client_id uuid references public.profiles(id) on delete set null, case_id uuid references public.cases(id) on delete cascade, title text not null default '', category public.document_category not null default 'other', file_path text, direction text not null default 'to_client', uploaded_by uuid references public.profiles(id) on delete set null, created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table if not exists public.document_versions (id uuid primary key default gen_random_uuid(), document_id uuid references public.documents(id) on delete cascade, file_path text, created_at timestamptz not null default now());
create table if not exists public.document_events (id uuid primary key default gen_random_uuid(), document_id uuid references public.documents(id) on delete cascade, action text, created_at timestamptz not null default now());
create table if not exists public.consultations (id uuid primary key default gen_random_uuid(), client_id uuid references public.profiles(id) on delete set null, lawyer_id uuid references public.profiles(id) on delete set null, subject text not null default '', details text, mode public.consultation_mode not null default 'in_person', status public.consultation_status not null default 'requested', attachment_path text, attachment_name text, attachment_mime text, attachment_size bigint not null default 0, reply text, replied_at timestamptz, replied_by uuid references public.profiles(id) on delete set null, created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table if not exists public.invoices (id uuid primary key default gen_random_uuid(), client_id uuid references public.profiles(id) on delete set null, invoice_number text not null, total_amount numeric(12,2) not null default 0, paid_amount numeric(12,2) not null default 0, status public.invoice_status not null default 'unpaid', created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table if not exists public.payments (id uuid primary key default gen_random_uuid(), invoice_id uuid references public.invoices(id) on delete cascade, amount numeric(12,2) not null, method text not null default 'cash', reference text, recorded_by uuid references public.profiles(id) on delete set null, created_at timestamptz not null default now());
create table if not exists public.notifications (id uuid primary key default gen_random_uuid(), user_id uuid references public.profiles(id) on delete cascade, title text not null default '', body text not null default '', kind text not null default 'general', data jsonb not null default '{}'::jsonb, is_read boolean not null default false, created_at timestamptz not null default now());
create table if not exists public.activity_log (id uuid primary key default gen_random_uuid(), actor_id uuid references public.profiles(id) on delete set null, action text not null, entity_type text, entity_id uuid, details jsonb not null default '{}'::jsonb, created_at timestamptz not null default now());
create table if not exists public.archive_records (id uuid primary key default gen_random_uuid(), entity_type text not null, entity_id uuid, snapshot jsonb, reason text, archived_by uuid references public.profiles(id) on delete set null, created_at timestamptz not null default now());
create table if not exists public.app_settings (key text primary key, value jsonb not null default '{}'::jsonb, updated_by uuid references public.profiles(id) on delete set null, updated_at timestamptz not null default now());

-- Neon: backend sets app.current_user_id per request
create or replace function public.current_user_id() returns uuid language sql stable as $$ select nullif(current_setting('app.current_user_id', true), '')::uuid $$;
create or replace function public.is_approved() returns boolean language sql stable security definer set search_path=public as $$ select coalesce((select status='approved' from public.profiles where id=public.current_user_id()), false) $$;
create or replace function public.is_staff() returns boolean language sql stable security definer set search_path=public as $$ select coalesce((select role in ('lawyer','assistant','admin') and status='approved' from public.profiles where id=public.current_user_id()), false) $$;
create or replace function public.has_permission(p_key text) returns boolean language sql stable security definer set search_path=public as $$ select coalesce((select status='approved' and (role='admin' or coalesce((permissions->>'admin')::boolean,false) or coalesce((permissions->>p_key)::boolean,false)) from public.profiles where id=public.current_user_id()),false); $$;
create or replace function public.is_admin() returns boolean language sql stable security definer set search_path=public as $$ select coalesce((select status='approved' and (role='admin' or coalesce((permissions->>'admin')::boolean,false)) from public.profiles where id=public.current_user_id()),false); $$;
create or replace function public.can_access_document(p_document_id uuid) returns boolean language sql stable security definer set search_path=public as $$ select exists (select 1 from public.documents d where d.id=p_document_id and ((d.owner_id=public.current_user_id() and public.is_approved()) or public.is_staff() or (d.case_id is not null and exists (select 1 from public.cases c where c.id=d.case_id and c.client_id=public.current_user_id() and public.is_approved())))) $$;

alter table public.profiles enable row level security;
alter table public.cases enable row level security;
alter table public.case_parties enable row level security;
alter table public.hearings enable row level security;
alter table public.documents enable row level security;
alter table public.document_versions enable row level security;
alter table public.document_events enable row level security;
alter table public.consultations enable row level security;
alter table public.invoices enable row level security;
alter table public.payments enable row level security;
alter table public.notifications enable row level security;
alter table public.activity_log enable row level security;
alter table public.archive_records enable row level security;
alter table public.app_settings enable row level security;

-- RLS policies (Neon: to public)
drop policy if exists profiles_select on public.profiles; create policy profiles_select on public.profiles for select to public using (id=public.current_user_id() or public.is_staff());
drop policy if exists profiles_update_self on public.profiles; create policy profiles_update_self on public.profiles for update to public using (id=public.current_user_id()) with check (id=public.current_user_id());
drop policy if exists profiles_admin_write on public.profiles; create policy profiles_admin_write on public.profiles for all to public using (public.is_staff()) with check (public.is_staff());
drop policy if exists cases_select on public.cases; create policy cases_select on public.cases for select to public using ((client_id=public.current_user_id() and public.is_approved()) or public.is_staff());
drop policy if exists cases_admin_write on public.cases; create policy cases_admin_write on public.cases for all to public using (public.has_permission('cases')) with check (public.has_permission('cases'));
drop policy if exists hearings_admin_write on public.hearings; create policy hearings_admin_write on public.hearings for all to public using (public.has_permission('cases')) with check (public.has_permission('cases'));
drop policy if exists invoices_admin_write on public.invoices; create policy invoices_admin_write on public.invoices for all to public using (public.has_permission('finance')) with check (public.has_permission('finance'));
drop policy if exists payments_admin_write on public.payments; create policy payments_admin_write on public.payments for all to public using (public.has_permission('finance')) with check (public.has_permission('finance'));
drop policy if exists archive_records_admin on public.archive_records; create policy archive_records_admin on public.archive_records for all to public using (public.has_permission('archive')) with check (public.has_permission('archive'));
drop policy if exists consultations_admin_update on public.consultations; create policy consultations_admin_update on public.consultations for update to public using (public.has_permission('consultations')) with check (public.has_permission('consultations'));
drop policy if exists app_settings_admin on public.app_settings; create policy app_settings_admin on public.app_settings for all to public using (public.has_permission('settings')) with check (public.has_permission('settings'));
drop policy if exists notifications_select on public.notifications; create policy notifications_select on public.notifications for select to public using (user_id=public.current_user_id() or public.is_staff());
drop policy if exists activity_log_insert on public.activity_log; create policy activity_log_insert on public.activity_log for insert to public with check (public.current_user_id() is not null);

-- _register_user (private, min password configurable)
create or replace function public._register_user(p_username text, p_phone text, p_password text, p_min_password int) returns jsonb language plpgsql security definer set search_path=public as $$
declare v_username text:=btrim(coalesce(p_username,'')); v_phone text:=regexp_replace(btrim(coalesce(p_phone,'')),'[^0-9+]','','g'); v_email text; v_id uuid:=gen_random_uuid();
begin
 if length(v_username)<3 or length(v_username)>40 then raise exception 'USERNAME_INVALID' using errcode='P0001'; end if;
 if v_username ~ '^[0-9+ ]+$' then raise exception 'USERNAME_NUMERIC' using errcode='P0001'; end if;
 if v_phone !~ '^\+?[0-9]{7,15}$' then raise exception 'PHONE_INVALID' using errcode='P0001'; end if;
 if length(coalesce(p_password,''))<greatest(coalesce(p_min_password,6),1) then raise exception 'PASSWORD_TOO_SHORT' using errcode='P0001'; end if;
 if exists (select 1 from public.profiles where username is not null and lower(username)=lower(v_username)) then raise exception 'USERNAME_TAKEN' using errcode='P0001'; end if;
 if exists (select 1 from public.profiles where phone=v_phone) then raise exception 'PHONE_TAKEN' using errcode='P0001'; end if;
 v_email:='u_'||replace(v_id::text,'-','')||'@almaghribi.app';
 insert into public.users (id,email,encrypted_password,phone,created_at,updated_at) values (v_id,v_email,crypt(p_password,gen_salt('bf')),v_phone,now(),now());
 insert into public.profiles (id,full_name,email,phone,username,status) values (v_id,v_username,v_email,v_phone,v_username,'pending') on conflict(id) do nothing;
 return jsonb_build_object('ok',true,'user_id',v_id,'status','pending');
exception when unique_violation then raise exception 'IDENTIFIER_TAKEN' using errcode='P0001'; end; $$;
revoke all on function public._register_user(text,text,text,int) from public;

create or replace function public.register_user(p_username text, p_phone text, p_password text) returns jsonb language sql security definer set search_path=public as $$ select public._register_user(p_username,p_phone,p_password,6); $$;
revoke all on function public.register_user(text,text,text) from public; grant execute on function public.register_user(text,text,text) to public;

create or replace function public.admin_create_client(p_full_name text, p_username text, p_phone text, p_password text) returns jsonb language plpgsql security definer set search_path=public as $$
declare v_result jsonb; v_id uuid; begin if not public.is_admin() then raise exception 'NOT_ADMIN' using errcode='P0001'; end if;
 v_result:=public._register_user(p_username,p_phone,p_password,4); v_id:=(v_result->>'user_id')::uuid;
 update public.profiles set full_name=coalesce(nullif(btrim(p_full_name),''),username,full_name), role='client', status='approved', decided_by=public.current_user_id(), decided_at=now() where id=v_id;
 insert into public.activity_log (actor_id,action,entity_type,entity_id,details) values (public.current_user_id(),'client_created','profile',v_id,jsonb_build_object('username',p_username,'phone',p_phone));
 return jsonb_build_object('ok',true,'user_id',v_id); end; $$;
revoke all on function public.admin_create_client(text,text,text,text) from public; grant execute on function public.admin_create_client(text,text,text,text) to public;

create or replace function public.admin_create_staff(p_full_name text, p_username text, p_phone text, p_password text, p_role text default 'assistant') returns jsonb language plpgsql security definer set search_path=public as $$
declare v_result jsonb; v_id uuid; v_role public.user_role; begin if not public.is_admin() then raise exception 'NOT_ADMIN' using errcode='P0001'; end if;
 v_role:=case when p_role in ('assistant','lawyer') then p_role::public.user_role else 'assistant'::public.user_role end;
 v_result:=public.register_user(p_username,p_phone,p_password); v_id:=(v_result->>'user_id')::uuid;
 update public.profiles set full_name=coalesce(nullif(btrim(p_full_name),''),p_username), role=v_role, status='approved' where id=v_id;
 insert into public.activity_log (actor_id,action,entity_type,entity_id,details) values (public.current_user_id(),'staff_created','profile',v_id,jsonb_build_object('role',v_role));
 return jsonb_build_object('ok',true,'user_id',v_id); end; $$;
revoke all on function public.admin_create_staff(text,text,text,text,text) from public; grant execute on function public.admin_create_staff(text,text,text,text,text) to public;

create or replace function public.admin_set_permissions(p_target uuid, p_permissions jsonb) returns jsonb language plpgsql security definer set search_path=public as $$
begin if not public.is_admin() then raise exception 'NOT_ADMIN' using errcode='P0001'; end if;
 if p_target=public.current_user_id() then raise exception 'CANNOT_MODIFY_SELF' using errcode='P0001'; end if;
 if not exists (select 1 from public.profiles where id=p_target) then raise exception 'USER_NOT_FOUND' using errcode='P0001'; end if;
 update public.profiles set permissions=coalesce(p_permissions,'{}'::jsonb), updated_at=now() where id=p_target;
 insert into public.activity_log (actor_id,action,entity_type,entity_id,details) values (public.current_user_id(),'permissions_updated','profile',p_target,coalesce(p_permissions,'{}'::jsonb));
 return jsonb_build_object('ok',true,'permissions',coalesce(p_permissions,'{}'::jsonb)); end; $$;
revoke all on function public.admin_set_permissions(uuid,jsonb) from public; grant execute on function public.admin_set_permissions(uuid,jsonb) to public;

create or replace function public.admin_set_status(p_target uuid, p_status public.user_status) returns jsonb language plpgsql security definer set search_path=public as $$
begin if not public.is_admin() then raise exception 'NOT_ADMIN' using errcode='P0001'; end if;
 if p_target=public.current_user_id() then raise exception 'CANNOT_MODIFY_SELF' using errcode='P0001'; end if;
 if p_status='pending' then raise exception 'INVALID_STATUS' using errcode='P0001'; end if;
 update public.profiles set status=p_status, decided_by=public.current_user_id(), decided_at=now(), rejection_reason=null where id=p_target and role<>'admin';
 if not found then raise exception 'USER_NOT_FOUND' using errcode='P0001'; end if;
 insert into public.activity_log (actor_id,action,entity_type,entity_id,details) values (public.current_user_id(),'user_'||p_status::text,'profile',p_target,'{}'::jsonb);
 return jsonb_build_object('ok',true); end; $$;
revoke all on function public.admin_set_status(uuid,public.user_status) from public; grant execute on function public.admin_set_status(uuid,public.user_status) to public;

create or replace function public.admin_delete_user(p_target uuid) returns jsonb language plpgsql security definer set search_path=public as $$
begin if not public.is_admin() then raise exception 'NOT_ADMIN' using errcode='P0001'; end if;
 if p_target=public.current_user_id() then raise exception 'CANNOT_MODIFY_SELF' using errcode='P0001'; end if;
 update public.users set deleted_at=now() where id=p_target; update public.profiles set status='rejected' where id=p_target;
 return jsonb_build_object('ok',true); end; $$;
revoke all on function public.admin_delete_user(uuid) from public; grant execute on function public.admin_delete_user(uuid) to public;

create or replace function public.update_my_profile(p_full_name text default null, p_phone text default null, p_national_id text default null, p_address text default null, p_avatar_url text default null) returns jsonb language plpgsql security definer set search_path=public as $$
begin if public.current_user_id() is null then raise exception 'UNAUTHENTICATED' using errcode='P0001'; end if;
 update public.profiles set full_name=coalesce(nullif(btrim(p_full_name),''),full_name), phone=coalesce(nullif(btrim(p_phone),''),phone), national_id=coalesce(nullif(btrim(p_national_id),''),national_id), address=coalesce(nullif(btrim(p_address),''),address), avatar_url=coalesce(nullif(btrim(p_avatar_url),''),avatar_url), updated_at=now() where id=public.current_user_id();
 return jsonb_build_object('ok',true,'user_id',public.current_user_id()); end; $$;
revoke all on function public.update_my_profile(text,text,text,text,text) from public; grant execute on function public.update_my_profile(text,text,text,text,text) to public;

create or replace function public.resolve_login(p_identifier text) returns text language sql stable security definer set search_path=public as $$
 with input as (select lower(btrim(coalesce(p_identifier,''))) as raw, regexp_replace(btrim(coalesce(p_identifier,'')),'[^0-9]','','g') as digits)
 select u.email from public.profiles p join public.users u on u.id=p.id cross join input i where u.deleted_at is null and ((p.username is not null and lower(p.username)=i.raw) or (p.phone is not null and length(i.digits)>=7 and (regexp_replace(p.phone,'[^0-9]','','g')=i.digits or regexp_replace(p.phone,'[^0-9]','','g') like '%'||i.digits or i.digits like '%'||regexp_replace(p.phone,'[^0-9]','','g')))) order by case when p.username is not null and lower(p.username)=i.raw then 0 else 1 end, length(regexp_replace(coalesce(p.phone,''),'[^0-9]','','g')) limit 1; $$;
revoke all on function public.resolve_login(text) from public; grant execute on function public.resolve_login(text) to public;

create or replace function public.request_consultation(p_mode text, p_subject text, p_details text default null, p_attachment_path text default null, p_attachment_name text default null, p_attachment_mime text default null, p_attachment_size bigint default 0) returns jsonb language plpgsql security definer set search_path=public as $$
declare v_client uuid:=public.current_user_id(); v_mode public.consultation_mode; v_id uuid;
begin if v_client is null then raise exception 'UNAUTHENTICATED' using errcode='P0001'; end if;
 if not public.is_approved() then raise exception 'ACCOUNT_NOT_APPROVED' using errcode='P0001'; end if;
 v_mode:=case when p_mode in ('in_person','video','written','phone') then p_mode::public.consultation_mode else 'in_person'::public.consultation_mode end;
 insert into public.consultations (client_id,subject,details,mode,attachment_path,attachment_name,attachment_mime,attachment_size) values (v_client,btrim(p_subject),p_details,v_mode,p_attachment_path,p_attachment_name,p_attachment_mime,coalesce(p_attachment_size,0)) returning id into v_id;
 return jsonb_build_object('ok',true,'consultation_id',v_id); end; $$;
revoke all on function public.request_consultation(text,text,text,text,text,text,bigint) from public; grant execute on function public.request_consultation(text,text,text,text,text,text,bigint) to public;

create or replace function public.reply_consultation(p_consultation_id uuid, p_reply text) returns jsonb language plpgsql security definer set search_path=public as $$
declare v_consultation public.consultations; v_admin_name text; begin if not public.has_permission('consultations') then raise exception 'NOT_ADMIN' using errcode='P0001'; end if;
 if p_reply is null or btrim(p_reply)='' then raise exception 'REPLY_REQUIRED' using errcode='P0001'; end if;
 select * into v_consultation from public.consultations where id=p_consultation_id for update; if v_consultation is null then raise exception 'CONSULTATION_NOT_FOUND' using errcode='P0001'; end if;
 select coalesce(nullif(btrim(full_name),''),'مدير النظام') into v_admin_name from public.profiles where id=public.current_user_id();
 update public.consultations set reply=btrim(p_reply), replied_at=now(), replied_by=public.current_user_id(), status=case when status='requested' then 'confirmed'::public.consultation_status else status end, updated_at=now() where id=p_consultation_id;
 insert into public.notifications (user_id,title,body,kind,data) values (v_consultation.client_id,'رد جديد على استشارتك',coalesce(v_admin_name,'مدير النظام')||' رد على استشارتك: '||v_consultation.subject,'consultation_reply',jsonb_build_object('consultation_id',p_consultation_id,'subject',v_consultation.subject,'reply',btrim(p_reply)));
 insert into public.activity_log (actor_id,action,entity_type,entity_id,details) values (public.current_user_id(),'consultation_replied','consultation',p_consultation_id,'{}'::jsonb);
 return jsonb_build_object('ok',true,'consultation_id',p_consultation_id); end; $$;
revoke all on function public.reply_consultation(uuid,text) from public; grant execute on function public.reply_consultation(uuid,text) to public;

-- Unified invoice / payment notifications (final version)
create or replace function public.notify_invoice_change() returns trigger language plpgsql security definer set search_path=public as $$
declare v_remaining numeric; begin v_remaining:=greatest(coalesce(new.total_amount,0)-coalesce(new.paid_amount,0),0);
 if tg_op='INSERT' then insert into public.notifications (user_id,title,body,kind,data) values (new.client_id,'فاتورة جديدة من المكتب','تم قيد مبلغ '||new.total_amount::text||' عليكم'||case when coalesce(new.paid_amount,0)>0 then ' وتم قيد مبلغ '||new.paid_amount::text||' لكم في حسابكم' else '' end||' والمتبقي عندكم '||v_remaining::text,'invoice',jsonb_build_object('invoice_id',new.id,'total',new.total_amount,'paid',new.paid_amount,'remaining',v_remaining));
 elsif tg_op='UPDATE' then if new.total_amount is distinct from old.total_amount or new.paid_amount is distinct from old.paid_amount or new.status is distinct from old.status then insert into public.notifications (user_id,title,body,kind,data) values (new.client_id,'تحديث على فاتورتك','تم تحديث الفاتورة رقم '||new.invoice_number||': تم قيد مبلغ '||new.total_amount::text||' عليكم'||case when coalesce(new.paid_amount,0)>0 then ' وتم قيد مبلغ '||new.paid_amount::text||' لكم في حسابكم' else '' end||' والمتبقي عندكم '||v_remaining::text,'invoice',jsonb_build_object('invoice_id',new.id,'total',new.total_amount,'paid',new.paid_amount,'remaining',v_remaining)); end if; end if; return new; end; $$;
drop trigger if exists invoices_notify_client on public.invoices; create trigger invoices_notify_client after insert or update on public.invoices for each row execute function public.notify_invoice_change();

create or replace function public.notify_document_change() returns trigger language plpgsql security definer set search_path=public as $$
begin if new.client_id is not null and coalesce(new.direction,'to_client')='to_client' then insert into public.notifications (user_id,title,body,kind,data) values (new.client_id,'مستند جديد من المكتب','أضاف المكتب مستندًا جديدًا: '||new.title,'document',jsonb_build_object('document_id',new.id,'title',new.title)); end if; return new; end; $$;
drop trigger if exists documents_notify_client on public.documents; create trigger documents_notify_client after insert on public.documents for each row execute function public.notify_document_change();

create or replace function public.record_payment(p_invoice_id uuid, p_amount numeric, p_method text default 'cash', p_reference text default null) returns jsonb language plpgsql security definer set search_path=public as $$
declare v_invoice public.invoices; v_paid numeric(12,2); v_remaining numeric(12,2); v_status public.invoice_status; v_phone text;
begin if not public.has_permission('finance') then raise exception 'NOT_ADMIN' using errcode='P0001'; end if;
 if p_amount is null or p_amount<=0 then raise exception 'INVALID_AMOUNT' using errcode='P0001'; end if;
 select * into v_invoice from public.invoices where id=p_invoice_id for update; if v_invoice is null then raise exception 'INVOICE_NOT_FOUND' using errcode='P0001'; end if;
 insert into public.payments (invoice_id,amount,method,reference,recorded_by) values (p_invoice_id,p_amount,coalesce(nullif(btrim(p_method),''),'cash'),p_reference,public.current_user_id());
 v_paid:=coalesce(v_invoice.paid_amount,0)+p_amount; v_status:=case when v_paid>=v_invoice.total_amount then 'paid' when v_paid>0 then 'partial' else 'unpaid' end::public.invoice_status;
 update public.invoices set paid_amount=v_paid, status=v_status, updated_at=now() where id=p_invoice_id;
 v_remaining:=greatest(v_invoice.total_amount-v_paid,0);
 insert into public.notifications (user_id,title,body,kind,data) values (v_invoice.client_id,'تم قيد دفعة جديدة','تم قيد مبلغ '||p_amount::text||' لكم في حسابكم والمتبقي عندكم '||v_remaining::text,'payment',jsonb_build_object('invoice_id',p_invoice_id,'amount',p_amount,'remaining',v_remaining));
 select phone into v_phone from public.profiles where id=v_invoice.client_id;
 insert into public.activity_log (actor_id,action,entity_type,entity_id,details) values (public.current_user_id(),'payment_recorded','invoice',p_invoice_id,jsonb_build_object('amount',p_amount,'remaining',v_remaining));
 return jsonb_build_object('ok',true,'paid',v_paid,'remaining',v_remaining,'status',v_status,'client_id',v_invoice.client_id,'client_phone',v_phone); end; $$;
revoke all on function public.record_payment(uuid,numeric,text,text) from public; grant execute on function public.record_payment(uuid,numeric,text,text) to public;

create or replace function public.archive_case(p_case_id uuid, p_reason text default null) returns uuid language plpgsql security definer set search_path=public as $$
declare v_id uuid; begin if not public.is_staff() then raise exception 'not authorized'; end if;
 insert into public.archive_records (entity_type,entity_id,snapshot,reason,archived_by) select 'case',c.id,to_jsonb(c),p_reason,public.current_user_id() from public.cases c where c.id=p_case_id returning id into v_id;
 if v_id is null then raise exception 'case not found'; end if;
 update public.cases set status='archived',updated_at=now() where id=p_case_id; return v_id; end; $$;
revoke all on function public.archive_case(uuid,text) from public; grant execute on function public.archive_case(uuid,text) to public;

-- Invoice numbers per client (final)
alter table public.invoices drop constraint if exists invoices_invoice_number_key;
create unique index if not exists invoices_client_number_uidx on public.invoices (client_id, invoice_number);
create index if not exists cases_plaintiff_idx on public.cases (plaintiff);
create index if not exists cases_defendant_idx on public.cases (defendant);
