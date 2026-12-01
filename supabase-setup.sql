create extension if not exists pgcrypto;
create table if not exists public.service_applications (
 id uuid primary key default gen_random_uuid(),
 application_no text not null unique,
 user_id uuid not null references auth.users(id) on delete cascade,
 service_type text not null check (service_type in ('bill-payment','digilocker','print-service','ippb-registration')),
 form_data jsonb not null default '{}'::jsonb,
 document_paths jsonb not null default '[]'::jsonb,
 status text not null default 'submitted' check (status in ('submitted','under_review','approved','rejected','completed')),
 payment_status text not null default 'pending' check (payment_status in ('pending','paid','failed','refunded')),
 payment_amount numeric(10,2), admin_note text,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists service_applications_user_created_idx on public.service_applications(user_id,created_at desc);
alter table public.service_applications enable row level security;
drop policy if exists "Users read own applications" on public.service_applications;
create policy "Users read own applications" on public.service_applications for select to authenticated using (auth.uid()=user_id);
drop policy if exists "Users create own applications" on public.service_applications;
create policy "Users create own applications" on public.service_applications for insert to authenticated with check (auth.uid()=user_id);
drop policy if exists "Admin read all applications" on public.service_applications;
create policy "Admin read all applications" on public.service_applications for select to authenticated using (auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid);
drop policy if exists "Admin update applications" on public.service_applications;
create policy "Admin update applications" on public.service_applications for update to authenticated using (auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid) with check (auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid);
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values ('application-documents','application-documents',false,10485760,array['image/jpeg','image/png','application/pdf']) on conflict (id) do update set public=false,file_size_limit=10485760,allowed_mime_types=array['image/jpeg','image/png','application/pdf'];
drop policy if exists "Users upload own application documents" on storage.objects;
create policy "Users upload own application documents" on storage.objects for insert to authenticated with check (bucket_id='application-documents' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists "Users read own application documents" on storage.objects;
create policy "Users read own application documents" on storage.objects for select to authenticated using (bucket_id='application-documents' and ((storage.foldername(name))[1]=auth.uid()::text or auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid));
drop policy if exists "Admin delete application documents" on storage.objects;
create policy "Admin delete application documents" on storage.objects for delete to authenticated using (bucket_id='application-documents' and auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid);
insert into public.portal_services(name,icon,description,form_url,sort_order,enabled)
select v.name,v.icon,v.description,'',v.sort_order,true
from (values
 ('Bill Payment','💡','बिजली, पानी, मोबाइल और DTH बिल सहायता',40),
 ('DigiLocker','🪪','DigiLocker दस्तावेज़ सहायता',41),
 ('Print Service','🖨️','PDF और फोटो प्रिंट अनुरोध',42),
 ('IPPB BC Registration','🏦','IPPB BC आवेदन सहायता',43)
) as v(name,icon,description,sort_order)
where not exists (select 1 from public.portal_services p where lower(p.name)=lower(v.name));


-- WALLET POINTS AND MANUAL UPI TOP-UP
create table if not exists public.wallet_accounts (
 user_id uuid primary key references auth.users(id) on delete cascade,
 balance_points bigint not null default 0 check (balance_points >= 0),
 updated_at timestamptz not null default now()
);
insert into public.wallet_accounts(user_id)
select id from auth.users
on conflict (user_id) do nothing;

create or replace function public.create_wallet_for_new_user()
returns trigger language plpgsql security definer set search_path=public
as $$ begin
 insert into public.wallet_accounts(user_id) values(new.id) on conflict(user_id) do nothing;
 return new;
end; $$;
drop trigger if exists create_wallet_after_signup on auth.users;
create trigger create_wallet_after_signup after insert on auth.users
for each row execute function public.create_wallet_for_new_user();

create table if not exists public.wallet_topups (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 amount numeric(10,2) not null check(amount > 0),
 utr text not null unique,
 proof_path text not null,
 points_to_credit bigint not null default 0 check(points_to_credit >= 0),
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 admin_note text,
 created_at timestamptz not null default now(),
 reviewed_at timestamptz
);
create index if not exists wallet_topups_user_created_idx on public.wallet_topups(user_id,created_at desc);

create table if not exists public.wallet_transactions (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 points bigint not null,
 transaction_type text not null check(transaction_type in ('credit','debit')),
 description text,
 reference_id uuid,
 created_at timestamptz not null default now()
);
create index if not exists wallet_transactions_user_created_idx on public.wallet_transactions(user_id,created_at desc);

create table if not exists public.wallet_settings (
 id boolean primary key default true check(id=true),
 qr_public_url text,
 upi_id text,
 updated_at timestamptz not null default now()
);
insert into public.wallet_settings(id) values(true) on conflict(id) do nothing;

alter table public.wallet_accounts enable row level security;
alter table public.wallet_topups enable row level security;
alter table public.wallet_transactions enable row level security;
alter table public.wallet_settings enable row level security;

drop policy if exists "Wallet user reads own balance" on public.wallet_accounts;
create policy "Wallet user reads own balance" on public.wallet_accounts for select to authenticated
using(auth.uid()=user_id or auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid);
drop policy if exists "Wallet user reads own topups" on public.wallet_topups;
create policy "Wallet user reads own topups" on public.wallet_topups for select to authenticated
using(auth.uid()=user_id or auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid);
drop policy if exists "Wallet user submits topup" on public.wallet_topups;
create policy "Wallet user submits topup" on public.wallet_topups for insert to authenticated
with check(auth.uid()=user_id and status='pending' and points_to_credit=0);
drop policy if exists "Wallet user reads own transactions" on public.wallet_transactions;
create policy "Wallet user reads own transactions" on public.wallet_transactions for select to authenticated
using(auth.uid()=user_id or auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid);
drop policy if exists "Wallet users read QR settings" on public.wallet_settings;
create policy "Wallet users read QR settings" on public.wallet_settings for select to authenticated using(true);
drop policy if exists "Admin updates QR settings" on public.wallet_settings;
create policy "Admin updates QR settings" on public.wallet_settings for update to authenticated
using(auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid)
with check(auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid);
drop policy if exists "Admin inserts QR settings" on public.wallet_settings;
create policy "Admin inserts QR settings" on public.wallet_settings for insert to authenticated
with check(auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid);

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values
 ('wallet-payment-qr','wallet-payment-qr',true,5242880,array['image/jpeg','image/png','image/webp']),
 ('wallet-payment-proofs','wallet-payment-proofs',false,10485760,array['image/jpeg','image/png','application/pdf'])
on conflict(id) do update set public=(excluded.id='wallet-payment-qr'),file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "Public can view wallet payment QR" on storage.objects;
create policy "Public can view wallet payment QR" on storage.objects for select using(bucket_id='wallet-payment-qr');
drop policy if exists "Admin uploads wallet payment QR" on storage.objects;
create policy "Admin uploads wallet payment QR" on storage.objects for insert to authenticated
with check(bucket_id='wallet-payment-qr' and auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid);
drop policy if exists "Admin updates wallet payment QR" on storage.objects;
create policy "Admin updates wallet payment QR" on storage.objects for update to authenticated
using(bucket_id='wallet-payment-qr' and auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid)
with check(bucket_id='wallet-payment-qr' and auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid);
drop policy if exists "Users upload own wallet proof" on storage.objects;
create policy "Users upload own wallet proof" on storage.objects for insert to authenticated
with check(bucket_id='wallet-payment-proofs' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists "Users and admin read wallet proof" on storage.objects;
create policy "Users and admin read wallet proof" on storage.objects for select to authenticated
using(bucket_id='wallet-payment-proofs' and ((storage.foldername(name))[1]=auth.uid()::text or auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid));

create or replace function public.admin_review_wallet_topup(p_topup_id uuid,p_action text,p_points bigint default 0,p_note text default null)
returns void language plpgsql security definer set search_path=public
as $$
declare t public.wallet_topups%rowtype;
begin
 if auth.uid() is distinct from 'a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid then raise exception 'Admin access required'; end if;
 if p_action not in ('approved','rejected') then raise exception 'Invalid action'; end if;
 select * into t from public.wallet_topups where id=p_topup_id for update;
 if not found then raise exception 'Top-up request not found'; end if;
 if t.status <> 'pending' then raise exception 'This request has already been reviewed'; end if;
 if p_action='approved' then
  if coalesce(p_points,0)<=0 then raise exception 'Points must be greater than zero'; end if;
  insert into public.wallet_accounts(user_id,balance_points) values(t.user_id,0) on conflict(user_id) do nothing;
  update public.wallet_accounts set balance_points=balance_points+p_points,updated_at=now() where user_id=t.user_id;
  insert into public.wallet_transactions(user_id,points,transaction_type,description,reference_id)
  values(t.user_id,p_points,'credit','Wallet top-up approved: '||t.utr,t.id);
  update public.wallet_topups set status='approved',points_to_credit=p_points,admin_note=p_note,reviewed_at=now() where id=t.id;
 else
  update public.wallet_topups set status='rejected',admin_note=p_note,reviewed_at=now() where id=t.id;
 end if;
end; $$;
revoke all on function public.admin_review_wallet_topup(uuid,text,bigint,text) from public;
grant execute on function public.admin_review_wallet_topup(uuid,text,bigint,text) to authenticated;

create or replace function public.admin_credit_wallet_by_email(p_email text,p_points bigint,p_note text default null)
returns void language plpgsql security definer set search_path=public
as $$
declare target_id uuid;
begin
 if auth.uid() is distinct from 'a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid then raise exception 'Admin access required'; end if;
 if coalesce(p_points,0)<=0 then raise exception 'Points must be greater than zero'; end if;
 select id into target_id from auth.users where lower(email)=lower(trim(p_email)) limit 1;
 if target_id is null then raise exception 'इस Email से कोई User नहीं मिला'; end if;
 insert into public.wallet_accounts(user_id,balance_points) values(target_id,0) on conflict(user_id) do nothing;
 update public.wallet_accounts set balance_points=balance_points+p_points,updated_at=now() where user_id=target_id;
 insert into public.wallet_transactions(user_id,points,transaction_type,description)
 values(target_id,p_points,'credit',coalesce(p_note,'Admin द्वारा Wallet Points जोड़े गए'));
end; $$;
revoke all on function public.admin_credit_wallet_by_email(text,bigint,text) from public;
grant execute on function public.admin_credit_wallet_by_email(text,bigint,text) to authenticated;

create or replace function public.admin_list_wallet_topups()
returns table(id uuid,user_email text,amount numeric,utr text,proof_path text,status text,created_at timestamptz,points_to_credit bigint,admin_note text)
language plpgsql security definer set search_path=public
as $$
begin
 if auth.uid() is distinct from 'a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid then raise exception 'Admin access required'; end if;
 return query select t.id,u.email::text,t.amount,t.utr,t.proof_path,t.status,t.created_at,t.points_to_credit,t.admin_note
 from public.wallet_topups t join auth.users u on u.id=t.user_id order by t.created_at desc limit 200;
end; $$;
revoke all on function public.admin_list_wallet_topups() from public;
grant execute on function public.admin_list_wallet_topups() to authenticated;


-- FIXED ₹10 SERVICE ACCESS CHARGE (1 point = ₹1)
-- Charges the signed-in retailer exactly 10 points per confirmed service use.
create or replace function public.charge_service_access(p_service_name text)
returns bigint
language plpgsql
security definer
set search_path=public
as $$
declare
 v_user_id uuid := auth.uid();
 v_balance bigint;
begin
 if v_user_id is null then raise exception 'कृपया पहले Login करें'; end if;
 if coalesce(trim(p_service_name),'') = '' then raise exception 'Service का नाम जरूरी है'; end if;

 insert into public.wallet_accounts(user_id,balance_points)
 values(v_user_id,0) on conflict(user_id) do nothing;

 select balance_points into v_balance
 from public.wallet_accounts
 where user_id=v_user_id
 for update;

 if coalesce(v_balance,0) < 10 then
  raise exception 'Wallet में पर्याप्त Points नहीं हैं। इस Service के लिए 10 Points चाहिए।';
 end if;

 update public.wallet_accounts
 set balance_points=balance_points-10,updated_at=now()
 where user_id=v_user_id;

 insert into public.wallet_transactions(user_id,points,transaction_type,description)
 values(v_user_id,10,'debit','Service charge: '||left(trim(p_service_name),120));

 return v_balance-10;
end;
$$;
revoke all on function public.charge_service_access(text) from public;
grant execute on function public.charge_service_access(text) to authenticated;
