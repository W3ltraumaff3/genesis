## Summary

<!-- What does this change do, and why? -->

## Related issues

<!-- Link issues or design notes, e.g. Closes #123. -->

## Type of change

- [ ] Bug fix
- [ ] New feature
- [ ] Refactor or performance work
- [ ] Documentation
- [ ] Build, CI or Docker
- [ ] Breaking change

## Checklist

- [ ] I ran the relevant tests and list the exact commands and results below.
- [ ] `npm run verify` passes, or I explain why it cannot run in this checkout.
- [ ] `npm run test:e2e` passes for visual or UI changes, or I explain why it cannot run.
- [ ] The deterministic engine is untouched by wall clock, network, filesystem or UI concerns: no `Math.random`, `Date`, `Date.now`, `performance.now`, timers, network or DOM access in the simulation tick path.
- [ ] Any randomness uses the seeded `Rng`, and any ordering change keeps a stable tie-break.
- [ ] Simulation state changes go through the validated command layer, and replay or hash tests are updated when behaviour changes.
- [ ] No secrets, tokens, `.env` files, save data or personal paths are included.
- [ ] Documentation, configuration examples and ADRs are updated where needed.
- [ ] Screenshots or a short recording are attached for visual changes, including day and night and both wide and close views where relevant.
- [ ] AI changes respect the scheduler: every provider call goes through `AiService`/`AiScheduler`, queue, duty, token and hourly caps plus the circuit breaker are not bypassed, output is validated, and the offline and mock paths still work.
- [ ] I did not commit generated build output, `node_modules`, coverage, Playwright reports or saves.

## Test evidence

```text
# Command and result, e.g.
# npm test
# npm run verify
```

## Notes for reviewers

<!-- Trade-offs, follow-up work, migrations, replay or protocol impact. -->
