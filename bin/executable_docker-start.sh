#!/usr/bin/env bash
set -euo pipefail

colima start
docker system info > /dev/null
