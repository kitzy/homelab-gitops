// The only code that talks to Splitwise. It can read three endpoints and make
// one kind of change: recording a payment that a friend made to the account
// owner. It cannot edit or delete anything, or add an expense.
const DEFAULT_BASE = "https://secure.splitwise.com/api/v3.0";
type Endpoint = "get_current_user" | "get_friends" | "get_expenses";

export interface SplitwiseEnv {
  SPLITWISE_API_KEY: string;
  SPLITWISE_API_BASE?: string; // tests only
}

export interface Money { currency_code: string; amount: string }
interface Person { id: number; first_name: string | null; last_name: string | null }
interface Friend extends Person { balance: Money[] }
interface Expense {
  id: number; date: string; created_at: string; updated_at: string; deleted_at: string | null;
  description: string; details: string | null; payment: boolean; cost: string; currency_code: string;
  group_id: number | null; category?: { name: string } | null;
  users: { user_id: number; user: Person; paid_share: string; owed_share: string; net_balance: string }[];
}

const nameOf = (p: Person) => [p.first_name, p.last_name].filter(Boolean).join(" ");

function check(res: Response) {
  if (res.status === 401) throw new Error("Splitwise rejected the API key.");
  if (res.status === 429) throw new Error("Splitwise rate limit reached. Try again in a few minutes.");
  if (!res.ok) throw new Error(`Splitwise returned HTTP ${res.status}.`);
}

async function get<T>(env: SplitwiseEnv, endpoint: Endpoint, query: Record<string, string> = {}): Promise<T> {
  const url = new URL(`${env.SPLITWISE_API_BASE ?? DEFAULT_BASE}/${endpoint}`);
  for (const [k, v] of Object.entries(query)) url.searchParams.set(k, v);
  const res = await fetch(url, { method: "GET", headers: { Authorization: `Bearer ${env.SPLITWISE_API_KEY}` } });
  check(res);
  return res.json() as Promise<T>;
}

export async function getBalances(env: SplitwiseEnv) {
  const { friends } = await get<{ friends: Friend[] }>(env, "get_friends");
  return friends.map((f) => ({ friend_id: f.id, name: nameOf(f), balance: f.balance }));
}

export interface ExpenseQuery {
  friend_id: number; dated_after?: string; dated_before?: string; updated_after?: string;
  limit: number; offset: number;
}

export async function listExpenses(env: SplitwiseEnv, q: ExpenseQuery) {
  const query: Record<string, string> = {};
  for (const [k, v] of Object.entries(q)) if (v !== undefined) query[k] = String(v);
  const { expenses } = await get<{ expenses: Expense[] }>(env, "get_expenses", query);
  return {
    // Splitwise gives no total. A full page means there may be more.
    next_offset: expenses.length === q.limit ? q.offset + q.limit : null,
    expenses: expenses.map((e) => ({
      id: e.id, date: e.date, description: e.description, notes: e.details,
      type: e.payment ? "payment" : "expense", cost: e.cost, currency: e.currency_code,
      category: e.category?.name ?? null, group_id: e.group_id,
      deleted: e.deleted_at !== null, updated_at: e.updated_at,
      shares: e.users.map((u) => ({
        user_id: u.user_id, name: nameOf(u.user), paid: u.paid_share, owes: u.owed_share, net: u.net_balance,
      })),
    })),
  };
}

export async function whoAmI(env: SplitwiseEnv) {
  const { user } = await get<{ user: Person }>(env, "get_current_user");
  return { user_id: user.id, name: nameOf(user) };
}

export interface Payment { friend_id: number; amount: string; date: string; reference: string; allow_same_amount: boolean }

const cents = (s: string) => Math.round(Number(s) * 100);
const shift = (date: string, days: number) => new Date(Date.parse(date) + days * 86_400_000).toISOString().slice(0, 10);

// Records money the friend already sent to the owner. Every check comes before
// the one POST, and each of them stops it.
export async function recordPayment(env: SplitwiseEnv, p: Payment) {
  const amount = cents(p.amount);
  if (amount <= 0) throw new Error("Nothing recorded: the amount must be more than zero.");
  if (Number.isNaN(Date.parse(p.date)) || shift(p.date, 0) !== p.date) throw new Error("Nothing recorded: that date doesn't exist.");
  if (p.date > new Date().toISOString().slice(0, 10)) throw new Error("Nothing recorded: the date is in the future.");

  const [{ user: owner }, { friends }, { expenses }] = await Promise.all([
    get<{ user: Person }>(env, "get_current_user"),
    get<{ friends: Friend[] }>(env, "get_friends"),
    get<{ expenses: Expense[] }>(env, "get_expenses", {
      friend_id: String(p.friend_id), dated_after: shift(p.date, -7), dated_before: shift(p.date, 8), limit: "100",
    }),
  ]);
  const friend = friends.find((f) => f.id === p.friend_id);
  if (!friend) throw new Error("Nothing recorded: no friend has that friend_id.");
  const owed = cents(friend.balance.find((b) => b.currency_code === "USD")?.amount ?? "0");
  if (amount > owed) throw new Error(`Nothing recorded: ${p.amount} is more than the ${(owed / 100).toFixed(2)} USD they owe.`);
  if (expenses.length === 100) throw new Error("Nothing recorded: too many entries around that date to rule out a duplicate.");

  const marker = `[ref ${p.reference}]`;
  // Deleted entries count here: if someone removed this payment, don't put it back.
  const same = expenses.find((e) => e.details?.includes(marker));
  if (same) throw new Error(`Nothing recorded: expense ${same.id} already has this reference${same.deleted_at ? ", and someone deleted it" : ""}.`);
  const twin = expenses.find((e) => e.payment && !e.deleted_at && cents(e.cost) === amount
    && e.users.some((u) => u.user_id === p.friend_id && cents(u.paid_share) > 0));
  if (twin && !p.allow_same_amount) {
    throw new Error(`Nothing recorded: payment ${twin.id} on ${twin.date.slice(0, 10)} is for the same amount, so this may already be there.`);
  }

  const cost = (amount / 100).toFixed(2);
  const res = await fetch(`${env.SPLITWISE_API_BASE ?? DEFAULT_BASE}/create_expense`, {
    method: "POST",
    headers: { Authorization: `Bearer ${env.SPLITWISE_API_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      payment: true, cost, currency_code: "USD", description: "Payment", group_id: 0,
      details: `Recorded by Claude ${marker}`,
      date: `${p.date}T12:00:00Z`,
      users__0__user_id: p.friend_id, users__0__paid_share: cost, users__0__owed_share: "0.00",
      users__1__user_id: owner.id, users__1__paid_share: "0.00", users__1__owed_share: cost,
    }),
  });
  check(res);
  // Splitwise answers 200 even when it refuses, with the reasons in errors.
  const { expenses: made, errors } = await res.json() as { expenses?: Expense[]; errors?: Record<string, unknown> };
  const e = made?.[0];
  if (!e || Object.keys(errors ?? {}).length) throw new Error(`Splitwise didn't accept it: ${JSON.stringify(errors ?? {})}`);
  return { recorded: true, id: e.id, date: e.date, amount: e.cost, currency: e.currency_code, saved_as_payment: e.payment };
}
