#!/bin/bash
# Start one component per terminal. The local demo uses the existing SQLite database.
set -eu
cd "$(dirname "$0")"
root=$PWD
export DB_ENGINE="${DB_ENGINE:-sqlite}"
export OMP_NUM_THREADS="${OMP_NUM_THREADS:-2}"
export OPENBLAS_NUM_THREADS="${OPENBLAS_NUM_THREADS:-1}"
case "${1:-}" in
  services)
    brew services start postgresql@17
    exec brew services start redis ;;
  macos|chrome|android|ios)
    cd frontend
    device=$1
    default_url=http://127.0.0.1:8000/api
    if [ "$device" = android ]; then
      device=${2:?Pass the Flutter device ID}
      default_url=http://10.0.2.2:8000/api
    elif [ "$device" = ios ]; then
      device=${2:-ios}
    fi
    exec flutter run -d "$device" "--dart-define=API_BASE_URL=${API_BASE_URL:-$default_url}" ;;
esac
cd "$root/backend"
python=.venv/bin/python
case "${1:-}" in
  api)
    "$python" manage.py migrate --check
    exec "$python" manage.py runserver 127.0.0.1:8000 --noreload ;;
  worker|beat)
    export CELERY_TASK_ALWAYS_EAGER=false
    export DB_FALLBACK_SQLITE=false
    if [ "$1" = worker ]; then
      exec "$python" -m celery -A smart_transport worker -P solo -c 1 -l info
    fi
    exec "$python" -m celery -A smart_transport beat -l info --schedule .venv/celerybeat-schedule ;;
  *) echo 'Usage: ./dev.sh api|macos|chrome|android DEVICE_ID|services|worker|beat' >&2; exit 2 ;;
esac
