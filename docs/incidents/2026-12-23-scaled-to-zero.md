# Practice incident: service scaled to zero

- **Type:** planned rehearsal on the lab cluster. No real users were affected.
- **Date:** 23 December 2026
- **Impact in the lab:** full outage of `secure-service` for 2 minutes 5 seconds
- **Evidence:** [the workflow run](https://github.com/DevOpsDerek/kind-argocd-platform-lab/actions/runs/51202793628)

## Summary

We scaled the service to zero by hand, as someone might by mistake. Argo CD is set to undo manual changes, so you might expect it to recover by itself. It did not, and Argo CD reported everything as in sync the whole time. An alert caught it after 117 seconds, and one command from the runbook fixed it in 7 seconds.

## Timeline

| Time (UTC) | What happened |
| --- | --- |
| 00:01:12 | The deployment is scaled to zero |
| 00:03:10 | `ServiceDown` fires, after 117 seconds. Argo CD shows **Synced** with zero replicas requested |
| 00:03:10 | The runbook fix is applied: scale to two |
| 00:03:17 | Two pods are ready and the service is back |
| 00:03:41 | The alert clears |

## Why nothing fixed it automatically

Two safety features each assumed that the other was in charge:

- **Argo CD** does not manage the number of replicas, because the autoscaler does. The number is not in Git, so there was no difference to correct.
- **The autoscaler** switches itself off when a deployment has zero replicas. Kubernetes treats that as a deliberate choice.

For comparison, the same rehearsal changed the image by hand. The image is in Git, so Argo CD put it back in one second and two pods kept serving.

## What went well

- The alert watches whether the service can be reached, not whether Argo CD is happy, so it caught a failure that the deployment tool could not see.
- The runbook named this exact cause, so there was nothing to work out.

## What to improve

| Action | Why | Status |
| --- | --- | --- |
| Rehearse this on every change to the lab | Proves that the alert and runbook still work | Done: it runs in CI |
| Find out sooner | Most of the outage was detection. The alert waits a minute on purpose, to avoid paging for a blip | Accepted for now |
| Stop people scaling to zero by accident | Prevention beats detection. An admission policy could refuse it in golden path namespaces | To do |

## Run it yourself

```bash
./scripts/lab.sh create
./scripts/game-day.sh
```
