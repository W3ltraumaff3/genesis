# 06 - Coding workflow and expiring DeepSeek credits

## Roles

Product owner approves visuals, scope and gameplay. Coordinator owns contracts and plans. Three parallel worktrees after scaffolding: engine/society, graphics/UI, server/AI; split later as dependencies clear. Separate QA/review and balancing sessions. No concurrent modifications to shared contracts or same worktree. Coordinator reviews diffs and tests before merge. Maximum 3 repair attempts per task; report blocker rather than infinite loop.

Use existing coding harness (e.g. Claude Code), isolated project directory, limited tools, no unrelated secrets. Confirm DeepSeek provider endpoint/model aliases/rates and exact credit expiry with official docs/dashboard before starting. Provider compatibility and rates are time-sensitive; this package intentionally does not promise a live rate or exact token count. Suggested model ID `deepseek-flash` and Anthropic-compatible endpoint must be verified before spending. Ensure default Opus/Sonnet/Haiku and subagent models do not silently select expensive alternatives. Use secure key injection, never commit it. Separate shell session to preserve normal Claude subscription configuration.

Example PowerShell (verify current compatibility):

```powershell
$env:ANTHROPIC_BASE_URL = 'https://api.deepseek.com/anthropic'
# Inject ANTHROPIC_AUTH_TOKEN securely before launching.
$env:ANTHROPIC_MODEL = 'deepseek-flash'
$env:ANTHROPIC_DEFAULT_OPUS_MODEL = 'deepseek-flash'
$env:ANTHROPIC_DEFAULT_SONNET_MODEL = 'deepseek-flash'
$env:ANTHROPIC_DEFAULT_HAIKU_MODEL = 'deepseek-flash'
$env:CLAUDE_CODE_SUBAGENT_MODEL = 'deepseek-flash'
claude --model deepseek-flash
```

Official documentation entry: https://api-docs.deepseek.com/ (verify integration and pricing). Ollama docs: https://docs.ollama.com/. Babylon docs: https://doc.babylonjs.com/. These are starting links, not current verification performed in this handoff.

## Credit allocation (spending ceilings, not predicted cost)

| Workstream | USD |
|---|---:|
| Architecture/contracts | 8 |
| Core engine and economy | 22 |
| Graphics, assets, UI and god interaction | 28 |
| Social/divinity mechanics | 12 |
| Ollama integration and scheduler | 10 |
| QA, playtesting and balancing | 10 |
| Reserve | 10 |
| Total | 100 |

Use a shared meter or verified harness usage reporting. Budget per ordinary task $2, complex task $5, larger allocations approved explicitly. 3 concurrent coding sessions maximum initially. Track input cache hit/miss, output including billed reasoning, rates, model, timestamp, agent/task, estimated cost and dashboard reconciliation. Cost = (uncached_input * rate_uncached + cached_input * rate_cached + output * rate_output)/1e6. Use actual current peak/off-peak rules only if verified. Reserve worst-case cost for in-flight requests and account for effective provider output limits. Do not assume setting max_tokens alone is a guaranteed cap. Enforce at a central gateway if available, otherwise manual checkpoints with small task limits and provider dashboard; don't claim a hard limit when not implemented. Stop at $90 unless reserve explicitly released; warnings at $50/$75/$90. Disable runtime cloud inference by default. No spending beyond promotional credits without approval.

## Use leftover credit well

After release gates, use DeepSeek for independent reviews, property-based tests, profiling analysis, original procedural asset scripts, expanded scenario presets, personality/dialogue templates that run offline, model strategy comparisons, and documentation. Run 100-1000 headless seeded simulations locally with inference disabled; summarize metrics and anomalies rather than uploading enormous raw logs; use held-out seeds for validation. Avoid paying to generate routine gameplay or launching unbounded self-improvement loops. Preserve useful artifacts after credits expire. Budget use is not itself a success metric.
