import { McpServer } from "@modelcontextprotocol/server";
import { createMcpHandler } from "agents/mcp/server";
import { createRemoteJWKSet, jwtVerify } from "jose";
import { z } from "zod";
import { getBalances, listExpenses, recordPayment, whoAmI, type SplitwiseEnv } from "./splitwise";

interface Env extends SplitwiseEnv { TEAM_DOMAIN: string; POLICY_AUD: string; ALLOWED_EMAIL: string }

let jwks: ReturnType<typeof createRemoteJWKSet> | undefined;

// Cloudflare Access handles sign-in. This checks its signed token again, so a
// mistake in the Access setup leaves the Worker closed rather than open.
async function isAllowed(request: Request, env: Env): Promise<boolean> {
  const token = request.headers.get("Cf-Access-Jwt-Assertion");
  if (!token || !env.TEAM_DOMAIN || !env.POLICY_AUD || !env.ALLOWED_EMAIL) return false;
  try {
    jwks ??= createRemoteJWKSet(new URL(`${env.TEAM_DOMAIN}/cdn-cgi/access/certs`));
    const { payload } = await jwtVerify(token, jwks, {
      issuer: env.TEAM_DOMAIN, audience: env.POLICY_AUD, algorithms: ["RS256"],
    });
    return typeof payload.email === "string" && payload.email.toLowerCase() === env.ALLOWED_EMAIL.toLowerCase();
  } catch {
    return false;
  }
}

const readOnly = { readOnlyHint: true, destructiveHint: false, openWorldHint: true };
const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Use YYYY-MM-DD");

async function reply(work: () => Promise<unknown>) {
  try {
    return { content: [{ type: "text" as const, text: JSON.stringify(await work()) }] };
  } catch (e) {
    return { isError: true, content: [{ type: "text" as const, text: e instanceof Error ? e.message : "Unknown error" }] };
  }
}

function createServer(env: Env) {
  const server = new McpServer({ name: "splitwise", version: "0.2.0" });

  server.registerTool("get_me", {
    description: "The Splitwise account this connector reads. Use its user_id to find the owner's share in list_expenses.",
    inputSchema: z.object({}), annotations: readOnly,
  }, () => reply(() => whoAmI(env)));

  server.registerTool("get_balances", {
    description: "Every Splitwise friend with friend_id and current balance. A positive amount means the friend owes the account owner; negative means the owner owes the friend.",
    inputSchema: z.object({}), annotations: readOnly,
  }, () => reply(() => getBalances(env)));

  server.registerTool("list_expenses", {
    description: "Expenses and payments shared with one friend. type is 'payment' for a settle-up and 'expense' otherwise. Skip rows where deleted is true. Repeat with next_offset until it is null.",
    inputSchema: z.object({
      friend_id: z.number().int().describe("From get_balances"),
      dated_after: isoDate.optional(), dated_before: isoDate.optional(),
      updated_after: isoDate.optional().describe("Also finds older items that were edited or deleted since"),
      limit: z.number().int().min(1).max(100).default(50), offset: z.number().int().min(0).default(0),
    }),
    annotations: readOnly,
  }, (q) => reply(() => listExpenses(env, q)));

  server.registerTool("record_payment", {
    description: "Record a USD payment that a friend already made to the account owner, which lowers what they owe. It moves no money. The friend can see it, and Splitwise may notify them. Refuses likely duplicates and anything above their balance. There is no tool to undo it.",
    inputSchema: z.object({
      friend_id: z.number().int().describe("From get_balances"),
      amount: z.string().regex(/^\d{1,5}(\.\d{2})?$/, "Use dollars, like 850 or 850.00"),
      date: isoDate.describe("The day the money arrived"),
      reference: z.string().regex(/^[\w-]{6,64}$/).describe("The ID of the deposit this records, such as its Monarch transaction ID. Each one can be recorded once."),
      allow_same_amount: z.boolean().default(false).describe("Only true if the owner confirmed that a payment of the same amount within a week is a separate one"),
    }),
    annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: true },
  }, (p) => reply(() => recordPayment(env, p)));

  return server;
}

export default {
  async fetch(request, env, ctx) {
    if (!(await isAllowed(request, env))) return new Response("Forbidden", { status: 403 });
    return createMcpHandler(() => createServer(env))(request, env, ctx);
  },
} satisfies ExportedHandler<Env>;
