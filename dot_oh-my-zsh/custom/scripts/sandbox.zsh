SANDBOX_DIR=~/Coding/Sandbox
SANDBOX_CONTAINER=sandbox-workspace
# herdr-relay.ts writes each pane's latest omp session id here
SANDBOX_OMP_SESSIONS=$SANDBOX_DIR/.data/sandbox-omp

# Stops what an earlier `sandbox omp` left running for this pane. docker exec does not end its
# process when the client dies (herdr restart, pane killed), and a live owner would make the
# resumed omp write to a new session.
_SANDBOX_KILL_PANE='
pids() {
  for p in /proc/[0-9]*; do
    tr "\0" "\n" 2>/dev/null < "$p/environ" | grep -qx "HERDR_PANE_ID=$1" && echo "${p#/proc/}"
  done
}
found=$(pids "$1")
[ -n "$found" ] || exit 0
kill $found 2>/dev/null
for i in $(seq 50); do [ -n "$(pids "$1")" ] || exit 0; sleep 0.1; done
kill -9 $(pids "$1") 2>/dev/null
'

# omp's Ctrl+Z stops its own process group with SIGSTOP. Under docker exec no job-control shell
# is there to continue it, so the pane hangs. This bash puts omp in its own job and resumes it
# right away (exit status 147 = stopped by SIGSTOP), so Ctrl+Z is a no-op instead.
# docker exec starts with umask 0000 and bash -c skips .bashrc, so the umask is set here too.
_SANDBOX_RESUME_ON_STOP='
umask 022
set -m
"$@"
code=$?
while [ $code -eq 147 ]; do
  fg >/dev/null
  code=$?
done
exit $code
'

_sandbox_shell () {
  cd $SANDBOX_DIR && make shell
}

_sandbox_started_at () {
  docker inspect -f '{{if .State.Running}}{{.State.StartedAt}}{{end}}' $SANDBOX_CONTAINER 2>/dev/null
}

# Runs omp in the container from the matching folder and reconnects after a container restart;
# quitting omp normally ends it. herdr's resume command after its own restart is `sandbox omp <id>`.
_sandbox_omp () {
  local workspace=$SANDBOX_DIR/workspace
  if [[ $PWD != $workspace && $PWD != $workspace/* ]]; then
    echo "sandbox omp: $PWD is not under $workspace" >&2
    return 1
  fi
  local container_cwd=/home/sandbox/workspace${PWD#$workspace}
  local session_id=$1
  local session_file=
  [[ -n $HERDR_PANE_ID ]] && session_file=$SANDBOX_OMP_SESSIONS/$HERDR_PANE_ID
  [[ -z $session_id && -f $session_file ]] && session_id=$(<$session_file)
  # a session with no turn yet was never written to disk, so it cannot be restored
  [[ -n $session_id ]] && ! _sandbox_session_saved $session_id && session_id=

  local started_at exit_code
  while true; do
    started_at=$(_sandbox_started_at)
    if [[ -z $started_at ]]; then
      echo "sandbox omp: waiting for $SANDBOX_CONTAINER..."
      while [[ -z $started_at ]]; do
        sleep 2
        started_at=$(_sandbox_started_at)
      done
    fi
    [[ -n $HERDR_PANE_ID ]] && docker exec -u sandbox $SANDBOX_CONTAINER sh -c $_SANDBOX_KILL_PANE sh $HERDR_PANE_ID

    docker exec -it -u sandbox -w $container_cwd -e HERDR_ENV -e HERDR_PANE_ID $SANDBOX_CONTAINER \
      bash -c $_SANDBOX_RESUME_ON_STOP bash omp ${session_id:+--restore=$session_id}
    exit_code=$?

    if (( exit_code == 0 )); then
      [[ -n $session_file ]] && rm -f $session_file
      return 0
    fi
    # docker exec drops as soon as the container begins stopping, before StartedAt changes, so
    # wait up to 10s for a stop or restart to show up before deciding omp itself failed
    local restarted= i
    for i in {1..20}; do
      [[ $(_sandbox_started_at) != $started_at ]] && { restarted=1; break; }
      sleep 0.5
    done
    [[ -z $restarted ]] && return $exit_code
    [[ -f $session_file ]] && session_id=$(<$session_file)
    [[ -n $session_id ]] && ! _sandbox_session_saved $session_id && session_id=
  done
}

_sandbox_session_saved () {
  [[ -n $(print -l $SANDBOX_DIR/omp/agent/sessions/*/*_$1.jsonl(N)) ]]
}

_sandbox_usage () {
  echo 'Usage: sandbox [command...]'
  echo '       sandbox omp [session-id]'
  echo 'Supported commands: cd, workspace, shell, omp (default)'
}

sandbox () {
  if [ $# -ne 0 ]; then
    while [ $# != 0 ]; do
      case $1 in
        cd)
          cd $SANDBOX_DIR
          ;;

        workspace)
          cd $SANDBOX_DIR/workspace
          ;;

        shell)
          _sandbox_shell
          ;;

        omp)
          shift
          _sandbox_omp "$@"
          return
          ;;

        help|-h|-help|--help)
          _sandbox_usage
          return
          ;;

        *)
          echo 'Unknown command:' $1
          _sandbox_usage
          return
          ;;
      esac

      shift
    done
  else
    _sandbox_omp
  fi
}

_sandbox_completion () {
  _shared_generate_completion 'cd workspace shell omp'
}

complete -F _sandbox_completion sandbox
