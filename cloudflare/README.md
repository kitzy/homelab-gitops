# cloudflare/

Cloudflare Workers and the Access applications in front of them. DNS and tunnels are in
[`dns/`](../dns/), and R2 is in [`do/`](../do/).

Applied by [`cloudflare-terraform.yaml`](../.github/workflows/cloudflare-terraform.yaml): build, test, and
plan on pull requests, then apply on merge. State is encrypted in the R2 bucket `kitzy-tofu-state` (key
`cloudflare/terraform.tfstate`). The shared state setup is in
[`tailscale/README.md`](../tailscale/README.md#one-time-setup).

| Path | Contents |
| --- | --- |
| `workers/splitwise-mcp/` | The Worker's code and tests |
| `terraform/splitwise_mcp.tf` | The Worker, its address, and its Access application |

## splitwise-mcp

A connector that lets Claude read Splitwise and record payments, at
`https://splitwise-mcp.kitzy.workers.dev/mcp`.

- **One kind of write.** `record_payment` records money a friend already sent. It can't edit or delete
  anything, or add an expense. It refuses a deposit that was already recorded, a payment of the same amount
  within a week, and anything above what the friend owes. The API key itself can do more, because Splitwise
  has no limited keys, so keep those limits in `src/splitwise.ts`.
- **One user.** Access handles sign-in and allows one email address. The Worker checks Access's signed
  token again, so it refuses every request if Access is misconfigured or removed.
- **Tools:** `get_me`, `get_balances`, `list_expenses`, and `record_payment`.

### One-time setup

Do this before merging, or the plan fails.

1. **Splitwise API key:** register an app at <https://secure.splitwise.com/apps>, then create an API key on
   its page.
2. **Cloudflare API token:** a custom token for the Kitzy account with **Workers Scripts: Edit** and
   **Access: Apps and Policies: Edit**.
3. **1Password**, vault `GitHub`:

   | Reference | Value |
   | --- | --- |
   | `op://GitHub/Splitwise/api_key` | The key from step 1 |
   | `op://GitHub/Splitwise/allowed_email` | The email address you'll sign in to Access with |
   | `op://GitHub/Cloudflare Workers Terraform/api_token` | The token from step 2 |

4. **After the merge:** in Claude, add a custom connector with the address above and sign in.

To change a secret, update 1Password and run the workflow by hand on `main`.

### Working on it

```sh
cd cloudflare/workers/splitwise-mcp
npm ci
npm run typecheck
npm test   # runs the built Worker against a fake Splitwise and a fake Access
```
