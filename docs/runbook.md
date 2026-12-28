# Runbook: VolleyScoreHighErrorRate

**Meaning:** for at least a minute, more than 5% of requests to `/matches` and `/stats` returned 5xx.

## 1. Look

```bash
kubectl -n volleyscore get pods
kubectl -n volleyscore logs deploy/volleyscore --tail=50
helm history volleyscore -n volleyscore
```

In Grafana check when the errors started, and whether traffic or CPU changed at the same moment.

## 2. Act

| What you see | Likely cause | What to do |
|---|---|---|
| Errors started right after a deploy | bad release | `helm rollback volleyscore <revision> -n volleyscore` |
| App pods `0/1`, `postgres-0` missing or not ready | database is down | `kubectl -n volleyscore describe statefulset postgres`. If it was scaled to 0: `kubectl -n volleyscore scale statefulset postgres --replicas=1` |
| Pods ready, database errors in the logs | missing table or wrong credentials | read the exception in the logs, check the `volleyscore-db` Secret |
| Pods restarting | crash or out of memory | `kubectl -n volleyscore describe pod <pod>` and `kubectl -n volleyscore logs <pod> --previous` |

## 3. Confirm

`/ready` returns 200, the error panel is back to 0 and the alert is inactive on `http://localhost:9090/alerts`.

## Known gap

The alert counts only requests that reach the app. When the database is down, `/ready` fails and the pods stop
receiving traffic, so clients get errors from Envoy that this alert does not see. Watch pod readiness too.
