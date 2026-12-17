-- LAMMETNA V14: additive/safe coin & gift repair + voice storage read policy
-- Run in Supabase SQL Editor. Does not delete tables, accounts, messages, rooms, or balances.

-- Ensure authenticated participants can create signed URLs for voice files only
-- when the matching voice_notes row grants them access.
drop policy if exists "voice notes accessible to authorized participants" on storage.objects;
create policy "voice notes accessible to authorized participants"
on storage.objects for select to authenticated
using (
  bucket_id = 'voice-notes'
  and exists (
    select 1 from public.voice_notes vn
    where vn.storage_path = storage.objects.name
      and (
        vn.sender_id = (select auth.uid())
        or (vn.room_id is not null and exists (
          select 1 from public.room_members rm
          where rm.room_id = vn.room_id and rm.user_id = (select auth.uid())
        ))
        or (vn.conversation_id is not null and exists (
          select 1 from public.private_conversations pc
          where pc.id = vn.conversation_id
            and (pc.user1 = (select auth.uid()) or pc.user2 = (select auth.uid()))
        ))
      )
  )
);

-- Owner has a virtual unlimited balance: no debit/check is applied to owner.
-- Members still need enough balance for transfers and gifts.
create or replace function public.lammetna_owner_grant_coins(
  p_user_id uuid, p_amount bigint, p_note text default null
) returns bigint
language plpgsql security definer set search_path = public
as $$
declare new_balance bigint;
begin
  if not exists (select 1 from public.user_roles where user_id=auth.uid() and role='owner') then
    raise exception 'Only the platform owner can grant coins';
  end if;
  if p_amount is null or p_amount < 1 then raise exception 'Invalid coin amount'; end if;
  if not exists(select 1 from auth.users where id=p_user_id) then raise exception 'User not found'; end if;
  insert into public.coin_wallets(user_id,balance) values(p_user_id,0) on conflict(user_id) do nothing;
  update public.coin_wallets set balance=balance+p_amount,updated_at=now()
    where user_id=p_user_id returning balance into new_balance;
  insert into public.coin_transactions(to_user_id,amount,kind,note)
    values(p_user_id,p_amount,'grant',left(coalesce(p_note,'منحة من مالك المنصة'),250));
  return new_balance;
end;
$$;

create or replace function public.lammetna_transfer_coins(p_to_user uuid, p_amount bigint)
returns bigint language plpgsql security definer set search_path = public
as $$
declare sender uuid := auth.uid(); sender_balance bigint; receiver_balance bigint; sender_is_owner boolean;
begin
  if sender is null then raise exception 'Authentication required'; end if;
  if p_to_user is null or p_to_user=sender then raise exception 'Invalid recipient'; end if;
  if p_amount is null or p_amount < 1 then raise exception 'Invalid coin amount'; end if;
  if not exists(select 1 from auth.users where id=p_to_user) then raise exception 'User not found'; end if;
  sender_is_owner := exists(select 1 from public.user_roles where user_id=sender and role='owner');
  insert into public.coin_wallets(user_id,balance) values(sender,0),(p_to_user,0) on conflict(user_id) do nothing;
  perform 1 from public.coin_wallets where user_id in (sender,p_to_user) order by user_id for update;
  select balance into sender_balance from public.coin_wallets where user_id=sender;
  if not sender_is_owner and sender_balance < p_amount then raise exception 'Insufficient coins'; end if;
  if not sender_is_owner then
    update public.coin_wallets set balance=balance-p_amount,updated_at=now() where user_id=sender;
  end if;
  update public.coin_wallets set balance=balance+p_amount,updated_at=now() where user_id=p_to_user returning balance into receiver_balance;
  insert into public.coin_transactions(from_user_id,to_user_id,amount,kind,note)
    values(sender,p_to_user,p_amount,'transfer',case when sender_is_owner then 'توزيع من رصيد المالك غير المحدود' else 'تحويل بين الأعضاء' end);
  return receiver_balance;
end;
$$;

create or replace function public.lammetna_send_gift(p_to_user uuid, p_gift_id uuid)
returns bigint language plpgsql security definer set search_path = public
as $$
declare sender uuid := auth.uid(); gift_cost bigint; receiver_balance bigint; sender_is_owner boolean;
begin
  if sender is null then raise exception 'Authentication required'; end if;
  if p_to_user is null or p_to_user=sender then raise exception 'Invalid recipient'; end if;
  if not exists(select 1 from auth.users where id=p_to_user) then raise exception 'User not found'; end if;
  select cost into gift_cost from public.coin_gifts where id=p_gift_id and is_active=true;
  if gift_cost is null then raise exception 'Gift unavailable'; end if;
  sender_is_owner := exists(select 1 from public.user_roles where user_id=sender and role='owner');
  insert into public.coin_wallets(user_id,balance) values(sender,0),(p_to_user,0) on conflict(user_id) do nothing;
  perform 1 from public.coin_wallets where user_id in (sender,p_to_user) order by user_id for update;
  if not sender_is_owner and (select balance from public.coin_wallets where user_id=sender) < gift_cost then
    raise exception 'Insufficient coins';
  end if;
  if not sender_is_owner then
    update public.coin_wallets set balance=balance-gift_cost,updated_at=now() where user_id=sender;
  end if;
  update public.coin_wallets set balance=balance+gift_cost,updated_at=now() where user_id=p_to_user returning balance into receiver_balance;
  insert into public.coin_transactions(from_user_id,to_user_id,amount,kind,gift_id,note)
    values(sender,p_to_user,gift_cost,'gift',p_gift_id,case when sender_is_owner then 'هدية من مالك المنصة - رصيد غير محدود' else 'إهداء بين الأعضاء' end);
  return receiver_balance;
end;
$$;

revoke all on function public.lammetna_owner_grant_coins(uuid,bigint,text) from public;
revoke all on function public.lammetna_transfer_coins(uuid,bigint) from public;
revoke all on function public.lammetna_send_gift(uuid,uuid) from public;
grant execute on function public.lammetna_owner_grant_coins(uuid,bigint,text) to authenticated;
grant execute on function public.lammetna_transfer_coins(uuid,bigint) to authenticated;
grant execute on function public.lammetna_send_gift(uuid,uuid) to authenticated;

-- Keep the audio bucket private. Existing bucket/files are not deleted or made public.
