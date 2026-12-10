#!/usr/bin/env bash
# Clean up AFTER evidence and the demo video are finished.
cd "$(dirname "$0")/.."
read -rp "Stop containers and DELETE the database volume and local images? [y/N] " a
if [ "$a" = "y" ] || [ "$a" = "Y" ]; then
  docker compose down -v --rmi all --remove-orphans
  docker system prune -f
fi
read -rp "Delete the ECR repository 'equipment-api' and all its images? [y/N] " b
if [ "$b" = "y" ] || [ "$b" = "Y" ]; then
  aws ecr delete-repository --repository-name equipment-api --region "${AWS_REGION:-us-east-1}" --force
fi
cat << 'MSG'

Manual cleanup (AWS Console, region us-east-1):
  1. Cloud9 -> select the environment -> Delete (this also terminates its EC2 instance).
  2. EC2 -> Instances: nothing in 'running' or 'stopped' state.
  3. EC2 -> Volumes: no leftover EBS volumes.  EC2 -> Elastic IPs: none allocated.
  4. CloudFormation: the aws-cloud9-* stack is gone.
  5. ECR: repository deleted (or empty).
  6. Learner Lab: take a final budget screenshot, then press 'End Lab'.
MSG
