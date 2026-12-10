# Testing Plan and Evidence

Environment: Cloud9 EC2 instance (t3.small, Amazon Linux 2023), Docker Compose stack `api` + `db`, tested through `http://localhost:8080`.

## How to run

```bash
cd ~/environment/equipment-loans
./scripts/run-all-tests.sh            # runs everything, writes logs to docs/evidence/logs/
```
Run the scripts one by one for the video or for individual screenshots (`./scripts/test-api.sh`, `./scripts/test-persistence.sh`, ...).
After changing the code, rebuild and push the image first: `./scripts/push-image.sh && ./scripts/deploy.sh`.

## Test matrix

| ID | Category | Scenario | Expected result | Evidence |
|---|---|---|---|---|
| F1 | Functional | Create, list, read, update (borrow and return), delete an item | 201, 200, 200, 200, 204 | `10-functional-test.png`, `logs/01-functional.log` |
| F2 | Functional | Missing field, invalid status, borrowed without borrower, unknown id | 400, 400, 400, 404 | same |
| P1 | Persistence | `docker compose restart`, then list items | Test item still present | `11-persistence-test.png`, `logs/02-persistence.log` |
| P2 | Persistence | `docker compose down` (containers deleted) then `up -d` | Test item still present, volume `pgdata` exists | same |
| R1 | Recovery | kill -9 on the API container's main process (simulated crash) | Container restarted automatically, `/health` 200 again | `12-recovery-test.png`, `logs/03-failure-recovery.log` |
| R2 | Recovery | `docker compose stop db`, then start it | API returns 503 while DB is down, recovers by itself, no data lost | same |
| R3 | Recovery (manual) | Stop the EC2 instance in the console, start it again, reopen Cloud9, `docker ps` | Both containers come back (`restart: unless-stopped`) | `13-instance-restart.png` |
| S1 | Security | No secrets in Git (working tree and history) | No `.env`, `.pem`, `.save`, AWS key patterns | `14-security-test.png`, `logs/04-security.log` |
| S2 | Security | DB port not published on the host | No listener on 5432, connection refused | same |
| S3 | Security | API container runs as non-root | uid is not 0 | same |
| S4 | Security | SQL injection string, URL injection, oversized and malformed input | Stored as text (201), 404, 400, 400; table intact | same |
| S5 | Security (manual) | From your laptop: `curl -m 5 http://<EC2-PUBLIC-IP>:8080/health` | Timeout (blocked by Security Group) | `15-external-access-blocked.png` |
| S6 | Security (manual) | Security Group inbound rules of the Cloud9 instance | No rule for 8080 or 5432 | `16-security-group.png` |

### Manual test R3 (instance restart)

1. EC2 console: select the Cloud9 instance, **Instance state > Stop instance**; wait for *Stopped*. Screenshot.
2. Open the Cloud9 environment again (this starts the instance), then in the terminal: `docker ps` and `curl localhost:8080/health`.
3. If the containers are not running, run `sudo systemctl enable --now docker` and repeat. Re-export the Learner Lab credentials if the session was restarted.

### Manual test S5 (external access)

Run `./scripts/test-security.sh`, which prints the instance public IP, then run the printed `curl` from your own laptop. A timeout shows that the port is not reachable from the internet.

## Additional evidence (deployment)

| File | Content |
|---|---|
| `01` to `07` (already in the repo) | ECR repository, Cloud9 environment, EC2 instance, caller identity, image push |
| `08-ecr-image-latest.png` | ECR console showing the pushed image tag `latest` |
| `09-docker-ps.png` | `docker ps` showing `api` and `db` (healthy) |
| `17-github-commits.png` | GitHub commit history |
| `18-budget-before.png`, `19-budget-after.png` | Learner Lab budget before and after the project |
| `20-cleanup-done.png` | EC2 instances list empty / environment deleted after cleanup |

## Results

| Run date | Group | Result |
|---|---|---|
| 10-12-2026 | Functional | 17 passed, 0 failed |
| 10-12-2026 | Persistence | PERSISTENCE OK |
| 10-12-2026 | Failure / recovery | RECOVERY OK |
| 10-12-2026 | Security | SECURITY CHECKS PASSED |
