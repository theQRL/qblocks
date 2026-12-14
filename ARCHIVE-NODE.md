# Run a QRL v2.0 archive node for qblocks

A continuously updated qblocks appearance index needs a synced QRL v2.0 archive and a running `qrlb scrape` process. **gqrl** preserves execution state for historical traces, **Qrysm** follows the live chain, and **qrlb** writes the appearance index. The explorer reads that index for address history. A fixed replay can backfill history through its last imported block.

## Before you start

Use a Linux host with persistent SSD storage, Git, Go, OpenSSL, and curl. Install Bash and jq on the machine running the health check. Plan for growing disk usage from both the archive and the qblocks index. Install a Go version that meets both clients’ module requirements.

Obtain the execution genesis or built-in network preset, consensus genesis, consensus config and peer information from your network operator. They must describe the same QRL v2.0 network. This fork expects 64-byte addresses and hashes. Some older public testnet artifacts use shorter addresses. Use the client pair and artifacts specified for your network release. [QRL Testnet V2 Linux instructions](https://test-zond.theqrl.org/testnet/running/linux)

The private devnet and archive replay were verified with [go-qrl e45bdc6](https://github.com/theQRL/go-qrl/commit/e45bdc6ad71edabc696646c9d308ef385d1a3578) and [Qrysm c206e42](https://github.com/theQRL/qrysm/commit/c206e42c454f10f96ee44e092d450d9ca2e68199). Public-network sync was not tested with this pair.

## QRL v2.0 RC1 Testnet

Use the operator-supplied RC1 `genesis.json`, `genesis.ssz`, and `config.yaml` together with the network's execution bootnodes and consensus bootstrap nodes. Both the execution chain ID and network ID are `32382` (`0x7e7e`). Use `blockTime = 60.0` in qblocks for its 60-second slots. A dedicated chain key such as `qrl-rc1-testnet` and a fresh index directory keep the testnet index separate from private development chains. Verify the archive's chain ID before starting the scraper. A read-only archive follows the existing validators and can serve the explorer's live and historical queries.

## 1. Build the clients

Clone the clients on the node host, then check out the versions specified for your network before building.

~~~sh
mkdir -p "$HOME/qrl-archive/bin"
cd "$HOME/qrl-archive"
git clone https://github.com/theQRL/go-qrl.git
git clone https://github.com/theQRL/qrysm.git
~~~

~~~sh
cd "$HOME/qrl-archive"
(cd go-qrl && go build -o ../bin/gqrl ./cmd/gqrl)
(cd qrysm && go build -o ../bin/beacon-chain ./cmd/beacon-chain)

umask 077
test -s jwt.hex || openssl rand -hex 32 > jwt.hex
~~~

Keep the JWT secret on the node host and reuse it across restarts. The examples below name the network files `el-genesis.json`, `genesis.ssz`, and `config.yaml`. Use the filenames supplied with your network.

## 2. Initialize and start gqrl

Use a fresh data directory. Select the hash state scheme at initialization. Switching a populated path-state database to hash state requires rebuilding, and enabling archive mode later cannot recover pruned state.

For a network with a custom execution genesis:

~~~sh
cd "$HOME/qrl-archive"
./bin/gqrl --datadir execution --state.scheme hash init el-genesis.json
~~~

Set `NETWORK_ID` to the network’s execution network ID and `LAN_IP` to the node host’s private IPv4 address. Start gqrl in a dedicated terminal or service:

~~~sh
cd "$HOME/qrl-archive"
NETWORK_ID=3151908    # Example private network ID
LAN_IP=192.168.1.20  # Replace with the node host's LAN address

./bin/gqrl --datadir execution --networkid "$NETWORK_ID" \
  --syncmode full --state.scheme hash --gcmode archive \
  --history.transactions 0 \
  --http --http.addr "$LAN_IP" --http.port 8545 \
  --http.api qrl,net,web3,debug \
  --authrpc.addr 127.0.0.1 --authrpc.port 8551 \
  --authrpc.jwtsecret "$PWD/jwt.hex"
~~~

For a built-in network, skip custom genesis initialization and use its documented preset flag in place of `--networkid`. Keep the full-sync, hash-state, and archive flags. Supply matching execution bootnodes if the client has no built-in peers. [gqrl source and options](https://github.com/theQRL/go-qrl)

Restrict TCP 8545 to the trusted machines running qblocks. The `debug` namespace exposes expensive tracing calls. Keep the JWT-authenticated Engine API on loopback. If you prefer SSH access, bind gqrl HTTP to `127.0.0.1` and run this on the qblocks machine:

~~~sh
ssh -N -L 127.0.0.1:18545:127.0.0.1:8545 user@qrl-node
~~~

Then use `http://127.0.0.1:18545` as the provider.

## 3. Start Qrysm

Start Qrysm in a second terminal on the same host. Add the network’s consensus bootnodes as `--bootstrap-node` arguments when required.

~~~sh
cd "$HOME/qrl-archive"
./bin/beacon-chain --datadir beacon \
  --genesis-state "$PWD/genesis.ssz" \
  --chain-config-file "$PWD/config.yaml" \
  --execution-endpoint http://127.0.0.1:8551 \
  --jwt-secret "$PWD/jwt.hex" \
  --accept-terms-of-use
~~~

This assumes a network with existing validators and reachable peers. On a private devnet, make sure the archive’s Qrysm instance can discover or connect to the devnet’s consensus peer. A query node needs no validator keys. Keep gqrl and Qrysm supervised as separate services for unattended operation. Use absolute paths in the service commands and retain their data directories and shared JWT file across restarts. If you are creating an isolated network that must produce its own blocks, run the matching validator setup alongside it. [QRL private-network guide](https://test-zond.theqrl.org/testnet/install/private-network)

Older examples may include `--contract-deployment-block`, which the tested Qrysm revision removed. Use the flags supported by your build.

## 4. Verify the archive from the qblocks machine

~~~sh
RPC=http://192.168.1.20:8545  # Use your LAN endpoint or SSH tunnel
rpc() {
  curl -fsS -H 'Content-Type: application/json' --data "$1" "$RPC"
}

rpc '{"jsonrpc":"2.0","id":1,"method":"qrl_chainId","params":[]}'
rpc '{"jsonrpc":"2.0","id":2,"method":"qrl_blockNumber","params":[]}'
rpc '{"jsonrpc":"2.0","id":3,"method":"qrl_syncing","params":[]}'
rpc '{"jsonrpc":"2.0","id":4,"method":"qrl_getBlockByNumber","params":["finalized",false]}'
rpc '{"jsonrpc":"2.0","id":5,"method":"debug_traceBlockByNumber","params":["0x5",{"tracer":"callTracer"}]}'
~~~

Check the JSON for an `error` field even when HTTP succeeds. Confirm the chain ID and compare the head with the network. Replace `0x5` with a known old block containing a transaction. An empty trace array for an empty block only checks endpoint availability. A new private network may take time to finalize its first checkpoint.

## 5. Configure qblocks and build the index

Use the `qrlb` source included in the [QRL fork](https://github.com/theQRL/trueblocks-core). Build `qrlb` as described in the [README](README.md#build-and-configure). Add a chain entry to `qblocks.toml` and make it the default if desired. Replace the sample provider, use the decimal value of `qrl_chainId`, and set `blockTime` to your network’s slot duration in seconds.

~~~toml
[version]
current = 'v5.0.0'

[settings]
defaultChain = 'qrl-local'

[chains.qrl-local]
chain = 'qrl-local'
chainId = '3151908'
rpcNamespace = 'qrl'
rpcProviders = ['http://192.168.1.20:8545']
symbol = 'QRL'
blockTime = 6.0
~~~

Existing installations can rename `trueBlocks.toml` to `qblocks.toml` in place. The old filename is read as a fallback.

For an isolated configuration, create a directory, put `qblocks.toml` there, and set `XDG_CONFIG_HOME` to that directory. To index genesis prefunds, add `config/qrl-local/allocs.csv` beneath it. Use the header `address,balance` and decimal balances in the smallest denomination. After a genesis reset, start with fresh cache and index directories and update the health check’s historical trace block.

Use persistent storage for the configuration and index. For example, place this TOML file at `$HOME/.local/share/qblocks/qblocks.toml` and run the following commands from the qblocks checkout. Substitute a known historical transaction-bearing block and one of its addresses.

~~~sh
export XDG_CONFIG_HOME="$HOME/.local/share/qblocks"
bin/qrlb status --chain qrl-local
bin/qrlb blocks --chain qrl-local --traces 5
bin/qrlb scrape --chain qrl-local
~~~

The scraper resumes from its existing index and keeps polling while it runs. Leave `--run_count` unset for continuous indexing. It needs both archive state and tracing on the configured RPC. Run one scraper per chain and index directory.

## 6. Run the scraper as a service and connect the explorer

On Linux with systemd, install the built command and create the user service directory. Stop any foreground scraper for this index before starting the service.

~~~sh
mkdir -p "$HOME/.local/bin" "$HOME/.config/systemd/user"
install -m 0755 bin/qrlb "$HOME/.local/bin/qrlb"
~~~

Save the following as `~/.config/systemd/user/qblocks-scrape.service`. Match its chain and configuration directory to the preceding section.

~~~ini
[Unit]
Description=qblocks appearance indexer

[Service]
Environment=XDG_CONFIG_HOME=%h/.local/share/qblocks
ExecStart=%h/.local/bin/qrlb scrape --chain qrl-local
Restart=always
RestartSec=15s

[Install]
WantedBy=default.target
~~~

~~~sh
systemctl --user daemon-reload
systemctl --user enable --now qblocks-scrape.service
journalctl --user -u qblocks-scrape.service -f
~~~

For startup at boot and operation after logout, an administrator can run `sudo loginctl enable-linger "$USER"` for the account running the service. [systemd loginctl documentation](https://www.freedesktop.org/software/systemd/man/latest/loginctl.html)

Run the explorer on the machine that holds the index. Set these values in the explorer’s `.env`, replacing the sample paths and addresses:

~~~dotenv
QRLB_BIN=/home/qrl/.local/bin/qrlb
QRL_CHAIN=qrl-local
QRL_RPC_URL=http://192.168.1.21:8545
TB_CONFIG_HOME=/home/qrl/.local/share/qblocks
TB_TRACE_CONFIG_HOME=/home/qrl/.local/share/qblocks
~~~

`QRL_RPC_URL` points to the live execution RPC. The explorer uses it for the live head and recent transactions. The TOML in this example points to the archive at `192.168.1.20`, so the scraper and trace queries use the archive. With a single node, use its archive RPC for both roles.

If the explorer uses a separate qrlb configuration for queries, keep the chain key the same and set its `[settings].indexPath` to the scraper’s index path. Compare the resolved paths with `qrlb status --chain qrl-local` using each configuration. `TB_TRACE_CONFIG_HOME` selects the archive configuration for traces and archive status. Address lookups use the index selected by `TB_CONFIG_HOME`.

Watch the scraper logs as the index catches up. Compare the newest finalized chunk with the archive and live network heads. The latest pending appearances can be in staging while qrlb accumulates the next finalized chunk. Verify coverage with an address known to appear in a block produced after the service started.

~~~sh
"$HOME/.local/bin/qrlb" status --chain qrl-local
"$HOME/.local/bin/qrlb" list --chain qrl-local "$QRL_ADDRESS"
~~~

Run these commands with the same `XDG_CONFIG_HOME` as the service. An empty address result is inconclusive when the relevant blocks are beyond the index’s coverage.

## 7. Monitor archive and index health with cron

Run [the archive health check](scripts/check-qrl-archive.sh) from the machine that needs the archive RPC. Give it the archive URL and a **separate live RPC** on the same chain. The check compares chain IDs and head heights, checks the archive’s sync status, and compares block hashes two blocks below the lower head. It also checks that the reference head is recent, so two stalled nodes at the same height do not pass indefinitely.

~~~sh
scripts/check-qrl-archive.sh http://192.168.1.20:8545 http://192.168.1.21:8545 12 0x5
~~~

The third argument defaults to 12 blocks. Choose a tolerance that fits the network’s block production and RPC latency. The optional fourth argument is a historical, transaction-bearing block in hex. Set it to a block you can trace successfully when provisioning the archive. `QRL_MAX_HEAD_AGE_SECONDS` defaults to 300. Adjust it for the network’s cadence, or use zero for a deliberately paused chain.

To check the index as well, set `QRL_INDEX_DIR` to the chain-specific directory containing `finalized/` and `staging/`. Use the resolved `indexPath` from `qrlb status --chain qrl-local` with the scraper’s configuration. Run this combined check as a user who can read that directory, on the indexer host or a machine where the directory is mounted.

The check compares the highest finalized or staged block with the live RPC head. The default allowed index lag is 24 blocks. Set `QRL_MAX_INDEX_LAG_BLOCKS` to allow for your scraper’s poll interval, normal archive lag and consolidation. A missing index or lag beyond the limit exits nonzero. Unripe files do not count toward indexed coverage.

Example crontab entry with a five-minute interval. Replace the paths and RPC endpoints. With cron mail configured, redirect stdout to suppress routine successes while keeping errors available for mail.

~~~cron
MAILTO=ops@example.com
QRL_INDEX_DIR=/home/qrl/.local/share/qblocks/unchained/qrl-local
QRL_MAX_INDEX_LAG_BLOCKS=24
*/5 * * * * /home/qrl/qblocks/scripts/check-qrl-archive.sh http://192.168.1.20:8545 http://192.168.1.21:8545 12 0x5 >/dev/null
~~~

For a split setup like the devnet, run the combined job on the host that owns the index, even when the archive and live RPC run in a VM. Keep the clocks on both hosts synchronized so the reference head age check is meaningful. If the index falls behind, check the scraper service logs and verify that it is following the same archive and chain as the health check.

## Optional: Rebuild an archive by replaying blocks

Use the matching execution genesis and a file of consecutive raw QRL blocks in RLP format, starting at block 1. An existing node with the block bodies and `debug` RPC enabled can export them using `debug_getRawBlock`. Concatenate the decoded bytes in height order, choose a stable range, and compare the imported head hash to the source.

~~~sh
cd "$HOME/qrl-archive"
./bin/gqrl --datadir replay --state.scheme hash init el-genesis.json
./bin/gqrl --datadir replay --state.scheme hash --gcmode archive \
  --history.transactions 0 import blocks.rlp
~~~

Serve the replay with the execution command above using `--datadir replay`. Choose different ports if the live node is on the same host. When served without a synced consensus client, the replay stays at its imported height and may lack a finalized checkpoint. A scraper can index the imported blocks. For continuous indexing, bring the archive into sync with Qrysm as in section 3 and check that its head keeps advancing alongside the live reference before using it as the scraper’s long-running source.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| No route to host or timeout | Test from the qblocks machine. Check the VM or LAN address and firewall. On macOS, check Local Network permission for the terminal app. |
| Connection refused | Confirm gqrl is running and listening on the configured address and port. |
| Trace method unavailable | Enable `debug` on the execution HTTP RPC and check the provider URL. |
| Explorer shows no indexed appearances for a known transaction | Compare the transaction height with the index’s coverage. Check that the scraper is running, its archive is advancing, and the explorer reads the same chain and index directory. |
| Historical state unavailable | Check that hash state was selected at initialization and the chain was replayed or synced in archive mode. |
| Genesis mismatch or unexpected address length | Verify both clients and all artifacts against the same network revision. Use a fresh data directory for a different genesis. |
