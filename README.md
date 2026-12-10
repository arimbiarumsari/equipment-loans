# Equipment Loans API (AWS Track B: Cloud9 (EC2) + Docker + ECR)

Individual project, AWS Cloud Computing. A REST API for managing equipment loans (add equipment, borrow, return, delete),
deployed as two Docker containers on an EC2 instance (provided through AWS Cloud9) with the API image stored in Amazon ECR.

## As-built architecture

![As-built architecture](docs/architecture.png)

```
Developer (browser) -> AWS Console -> Cloud9 environment (EC2 t3.small, Amazon Linux 2023)
                                         +-- docker compose
                                              +-- api  (Flask + gunicorn, non-root, image pulled from ECR)
                                              |     |
                                              |     v  internal Docker network
                                              +-- db   (postgres:16-alpine, named volume pgdata, no published port)

Tests: curl / scripts inside the Cloud9 terminal -> http://localhost:8080
```

> A standalone EC2 instance could not be launched in my Learner Lab account (`ec2:RunInstances` denied), so the same
> EC2-based design runs on the instance that Cloud9 creates. Because of that the API is **not exposed to the internet**;
> it is tested through `localhost` on the instance, and the Security Group blocks external access (verified in the tests).

### AWS services used

| Service | How it is used | Why / trade-off |
|---|---|---|
| Amazon ECR | Private registry for the `equipment-api` image | Keeps the build artefact in AWS; storage cost is negligible |
| Amazon EC2 (via Cloud9), EBS gp3 | Single t3.small host that runs Docker Compose | Required by the track; simple and cheap, but a single point of failure (no HA) |
| AWS Cloud9 | Browser IDE and terminal, creates and manages the EC2 instance | Workaround for the blocked `RunInstances` permission; auto-hibernates when idle |
| Amazon VPC (default) and Security Group | Network isolation; only the Cloud9-managed rules are open | No public API port, so the attack surface is minimal |
| IAM (Learner Lab role) | Temporary credentials give the AWS CLI access to ECR | No instance profile available; credentials expire with the lab session and are never stored in Git |
| AWS CloudFormation | Stack created automatically by Cloud9 | Deleted together with the Cloud9 environment during cleanup |

Not used on purpose: RDS, NAT Gateway, Load Balancer (cost). PostgreSQL runs in a container with a persistent volume instead of RDS.

## API

| Method | Endpoint | Description | Success |
|---|---|---|---|
| GET | `/health` | Health and database connectivity check | 200 (503 if DB down) |
| POST | `/equipment` | Create item (`name`, `category`) | 201 |
| GET | `/equipment` | List items | 200 |
| GET | `/equipment/{id}` | Item detail | 200 / 404 |
| PUT | `/equipment/{id}` | Update item or borrow/return (`status`, `borrower`) | 200 / 400 / 404 |
| DELETE | `/equipment/{id}` | Delete item | 204 / 404 |

Entity `equipment`: `id`, `name` (max 100), `category` (max 50), `status` (`available` or `borrowed`), `borrower` (required when borrowed), `created_at`.

```bash
curl -X POST localhost:8080/equipment -H "Content-Type: application/json" -d '{"name":"Proyektor Epson","category":"AV"}'
curl -X PUT  localhost:8080/equipment/1 -H "Content-Type: application/json" -d '{"status":"borrowed","borrower":"Budi"}'
```

## Repository structure

```
app/                 Flask application, Dockerfile, requirements.txt (dependencies)
docker-compose.yml   api + db services, volume, healthchecks, restart policy
.env.example         configuration template (copy to .env, never commit .env)
scripts/             push-image.sh, deploy.sh, test-*.sh, run-all-tests.sh, cleanup.sh
docs/                architecture.png, TESTING.md, DEMO-SCRIPT.md, evidence/ (screenshots + logs)
```

## Deployment steps (AWS Learner Lab, us-east-1)

1. Start Learner Lab and open the AWS Console (region **us-east-1**). Take a budget screenshot.
2. ECR: create the private repository `equipment-api`.
3. Cloud9: create an environment (New EC2 instance, `t3.small`, Amazon Linux 2023, timeout 30 minutes) and open it.
4. In the Cloud9 terminal check the tools and clone the repository:
   ```bash
   docker --version && docker compose version
   git clone https://github.com/arimbiarumsari/equipment-loans.git && cd equipment-loans
   ```
5. Export the temporary Learner Lab credentials (Learner Lab > AWS Details > AWS CLI). They expire with the session, so repeat in every new session:
   ```bash
   export AWS_ACCESS_KEY_ID=...  AWS_SECRET_ACCESS_KEY=...  AWS_SESSION_TOKEN=...  AWS_DEFAULT_REGION=us-east-1
   aws sts get-caller-identity
   ```
6. Create the configuration: `cp .env.example .env`, then set `DB_PASSWORD`, `AWS_ACCOUNT_ID` and `API_IMAGE` (`<ACCOUNT_ID>.dkr.ecr.us-east-1.amazonaws.com/equipment-api:latest`).
7. Build and push the image: `./scripts/push-image.sh`
8. Start the stack: `./scripts/deploy.sh`, then check `docker ps` (two containers, both healthy).
9. Run all tests and save the logs: `./scripts/run-all-tests.sh`

Local run without AWS: `cp .env.example .env && docker compose up -d --build` (leave `API_IMAGE` unset).

## Testing

`./scripts/run-all-tests.sh` runs four test groups and stores logs in `docs/evidence/logs/`:

| Group | Script | What it proves |
|---|---|---|
| Functional | `test-api.sh` | All CRUD endpoints, status codes and validation errors |
| Persistence | `test-persistence.sh` | Data survives container restart and container re-creation (named volume) |
| Failure / recovery | `test-failure-recovery.sh` | API crash is auto-restarted; DB outage gives 503 and the API recovers with no data loss |
| Security | `test-security.sh` | No secrets in Git, DB port not published, non-root container, injection and input validation |

Test plan, expected results and screenshots are in [docs/TESTING.md](docs/TESTING.md). The demo video outline is in [docs/DEMO-SCRIPT.md](docs/DEMO-SCRIPT.md).

## Security notes

- The database port is not published; only the `api` container reaches it through the Docker network.
- The API port is not opened in the Security Group; the Cloud9 instance is reachable only through the Cloud9 service.
- The API container runs as a non-root user; SQL is parameterised; input length and type are validated.
- No static AWS keys: only temporary Learner Lab credentials, exported in the terminal and never committed.
- `.env`, `.env.*` (except `.env.example`), `*.pem` and `*.save` are git-ignored.

## Cost control

Estimated usage is about 5 USD (t3.small for roughly 120 active hours, 20 GB EBS, ECR under 1 GB), about 12% of the 40 USD budget
(ceiling 60%). Cloud9 auto-hibernates after 30 idle minutes. Budget screenshots before and after are in `docs/evidence/`.

## Cleanup (after evidence and video are done)

```bash
./scripts/cleanup.sh        # removes containers, volume, local images, optionally the ECR repository
```
Then in the AWS Console: delete the Cloud9 environment (this terminates its EC2 instance), confirm there are no running or
stopped instances, EBS volumes or Elastic IPs, that the `aws-cloud9-*` CloudFormation stack is gone, and finish with **End Lab**.

## Known limitations

Single instance (no high availability), HTTP only (no TLS), database on the same host as the API (no managed backups),
API reachable only from the instance. A production version would use RDS, an Application Load Balancer with HTTPS, and an Auto Scaling group or ECS.
