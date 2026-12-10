#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf 'QRL archive check: %s\n' "$*" >&2
  exit 1
}

if [[ ${1:-} == --help ]]; then
  printf '%s\n' 'Usage: check-qrl-archive.sh ARCHIVE_RPC REFERENCE_RPC [MAX_LAG_BLOCKS] [TRACE_BLOCK_HEX]' \
    'QRL_MAX_HEAD_AGE_SECONDS defaults to 300. Set it to 0 to disable the reference timestamp check.' \
    'Set QRL_INDEX_DIR to the chain-specific index directory to check indexed height against the reference head.' \
    'QRL_MAX_INDEX_LAG_BLOCKS defaults to 24.'
  exit 0
fi

(( $# >= 2 && $# <= 4 )) || fail 'Run with --help for usage.'
archive=$1
reference=$2
max_lag=${3:-12}
trace_block=${4:-}
max_age=${QRL_MAX_HEAD_AGE_SECONDS:-300}
index_dir=${QRL_INDEX_DIR:-}
max_index_lag=${QRL_MAX_INDEX_LAG_BLOCKS:-24}
[[ -n $archive && -n $reference && ${archive%/} != "${reference%/}" ]] || fail 'Provide distinct archive and reference RPC URLs.'
[[ $max_lag =~ ^[0-9]{1,8}$ && $max_age =~ ^[0-9]{1,8}$ ]] || fail 'Lag and head age limits must be nonnegative decimal integers of at most eight digits.'
[[ $max_index_lag =~ ^[0-9]{1,8}$ ]] || fail 'The index lag limit must be a nonnegative decimal integer of at most eight digits.'
[[ -z $trace_block || $trace_block =~ ^0x(0|[1-9a-fA-F][0-9a-fA-F]{0,14})$ ]] || fail 'The trace block must be a hexadecimal RPC block quantity.'
max_lag=$((10#$max_lag))
max_age=$((10#$max_age))
max_index_lag=$((10#$max_index_lag))

indexed_height() {
  local path name end height=-1
  shopt -s nullglob
  # Address lookups use finalized chunks and staging. Unripe files do not count.
  for path in "$index_dir"/finalized/*.bin "$index_dir"/staging/*.txt; do
    [[ -f $path && -r $path ]] || continue
    name=${path##*/}
    if [[ $name =~ ^[0-9]{1,15}-([0-9]{1,15})\.(bin|txt)$ ]]; then
      end=$((10#${BASH_REMATCH[1]}))
      if (( end > height )); then height=$end; fi
    fi
  done
  (( height >= 0 )) || fail "No readable finalized or staging chunks in $index_dir."
  printf '%s\n' "$height"
}

rpc() {
  local endpoint=$1 method=$2 params=${3:-'[]'} request reply
  request=$(jq -cn --arg method "$method" --argjson params "$params" \
    '{jsonrpc:"2.0",id:1,method:$method,params:$params}')
  reply=$(curl --disable --fail --silent --show-error --connect-timeout 3 --max-time 12 \
    --header 'Content-Type: application/json' --data "$request" --url "$endpoint") \
    || fail "$method failed over HTTP for $endpoint."
  jq -ce 'if .jsonrpc == "2.0" and .id == 1 and has("result") and (.error == null)
             then {result}
             else error(.error.message // "invalid JSON-RPC response")
             end' <<< "$reply" \
    || fail "$method failed over JSON-RPC for $endpoint."
}

quantity() {
  local value=$1
  [[ $value =~ ^0x[0-9a-fA-F]{1,15}$ ]] || fail "Invalid RPC quantity: $value."
  printf '%s\n' "$((16#${value:2}))"
}

archive_chain=$(rpc "$archive" qrl_chainId | jq -er '.result | ascii_downcase | select(test("^0x[0-9a-f]+$"))') \
  || fail 'The archive did not report a chain ID.'
reference_chain=$(rpc "$reference" qrl_chainId | jq -er '.result | ascii_downcase | select(test("^0x[0-9a-f]+$"))') \
  || fail 'The reference did not report a chain ID.'
[[ $archive_chain == "$reference_chain" ]] || fail "Chain IDs differ (archive $archive_chain, reference $reference_chain)."

syncing=$(rpc "$archive" qrl_syncing) || exit 1
jq -e '.result == false' <<< "$syncing" >/dev/null || fail 'The archive reports that it is syncing.'

archive_header=$(rpc "$archive" qrl_getBlockByNumber '["latest",false]') || exit 1
reference_header=$(rpc "$reference" qrl_getBlockByNumber '["latest",false]') || exit 1
archive_height=$(quantity "$(jq -r '.result.number' <<< "$archive_header")") || exit 1
reference_height=$(quantity "$(jq -r '.result.number' <<< "$reference_header")") || exit 1
lower_head=$((archive_height < reference_height ? archive_height : reference_height))
higher_head=$((archive_height > reference_height ? archive_height : reference_height))
(( higher_head - lower_head <= max_lag )) \
  || fail "Heads differ by more than $max_lag blocks (archive $archive_height, reference $reference_height)."

if (( max_age > 0 )); then
  reference_time=$(quantity "$(jq -r '.result.timestamp' <<< "$reference_header")") || exit 1
  now=$(date +%s)
  (( now - reference_time <= max_age )) || fail "The reference head is older than $max_age seconds."
fi

# Compare two blocks below the lower head so a transient tip reorg can settle.
check_height=$((lower_head > 2 ? lower_head - 2 : 0))
printf -v check_params '["0x%x",false]' "$check_height"
archive_hash=$(rpc "$archive" qrl_getBlockByNumber "$check_params" |
  jq -er '.result.hash | ascii_downcase | select(test("^0x[0-9a-f]{128}$"))') || fail "No archive hash at block $check_height."
reference_hash=$(rpc "$reference" qrl_getBlockByNumber "$check_params" |
  jq -er '.result.hash | ascii_downcase | select(test("^0x[0-9a-f]{128}$"))') || fail "No reference hash at block $check_height."
[[ $archive_hash == "$reference_hash" ]] || fail "Block hashes differ at height $check_height."

if [[ -n $trace_block ]]; then
  trace_params=$(jq -cn --arg block "$trace_block" '[$block,{tracer:"callTracer"}]')
  traces=$(rpc "$archive" debug_traceBlockByNumber "$trace_params") || exit 1
  jq -e '.result | type == "array" and any(.[]; (.result | type) == "object")' <<< "$traces" >/dev/null \
    || fail "Block $trace_block returned no usable transaction traces."
fi

index_summary=''
if [[ -n $index_dir ]]; then
  index_height=$(indexed_height) || exit 1
  index_lag=$((reference_height > index_height ? reference_height - index_height : 0))
  (( index_lag <= max_index_lag )) \
    || fail "Index is $index_lag blocks behind the reference (indexed $index_height, reference $reference_height, limit $max_index_lag)."
  index_summary=", indexed $index_height ($index_lag blocks behind)"
fi

printf 'QRL archive healthy: archive %s, reference %s, matching block %s%s.\n' \
  "$archive_height" "$reference_height" "$check_height" "$index_summary"
