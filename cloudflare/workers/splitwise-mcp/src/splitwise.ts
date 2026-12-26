// The only code that talks to Splitwise. It can send GET requests to three
// fixed endpoints and nothing else, so it cannot add, edit or delete anything.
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

async function get<T>(env: SplitwiseEnv, endpoint: Endpoint, query: Record<string, string> = {}): Promise<T> {
  const url = new URL(`${env.SPLITWISE_API_BASE ?? DEFAULT_BASE}/${endpoint}`);
  for (const [k, v] of Object.entries(query)) url.searchParams.set(k, v);
  const res = await fetch(url, { method: "GET", headers: { Authorization: `Bearer ${env.SPLITWISE_API_KEY}` } });
  if (res.status === 401) throw new Error("Splitwise rejected the API key.");
  if (res.status === 429) throw new Error("Splitwise rate limit reached. Try again in a few minutes.");
  if (!res.ok) throw new Error(`Splitwise returned HTTP ${res.status}.`);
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
