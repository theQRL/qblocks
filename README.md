# qblocks

`qblocks` is a QRL v2.0 fork of TrueBlocks. Its `qrlb` CLI reads the chain and builds the address appearance index. Use it to inspect blocks, transactions, receipts, logs, and traces, query historical balances, call QRVM contracts, and build a local index of where addresses appear on-chain.

## Build and configure

Install Go 1.26.5 or newer. Build from the `qrlb/` source directory included in this repository:

~~~sh
mkdir -p bin
(cd qrlb && go build -o ../bin/qrlb .)
~~~

With CMake available, install the starter configuration:

~~~sh
cmake -P src/other/install/init_configs.cmake
~~~

The installer creates `qblocks.toml` on a fresh setup. Existing installs can rename `trueBlocks.toml` to `qblocks.toml` in the same directory. Until then, qrlb reads the old file when the new one is absent. If both exist, it uses `qblocks.toml`. It defaults to chain `qrl` and RPC `http://127.0.0.1:8545`. The config directory is `XDG_CONFIG_HOME` when set, `~/.local/share/trueblocks` on Linux, or `~/Library/Application Support/TrueBlocks` on macOS. Set the RPC URL, chain ID, and block time for your network.

See [Run a QRL v2.0 archive node](ARCHIVE-NODE.md) for node setup, LAN access, and RPC checks.

~~~sh
bin/qrlb blocks --chain qrl latest
bin/qrlb blocks --chain qrl --traces 5
bin/qrlb scrape --chain qrl
~~~

Replace block 5 with a historical block containing a transaction on your network. Scraping requires access to historical state and the `debug` RPC namespace. Once the local index covers an address’s activity, use `bin/qrlb list --chain qrl "$QRL_ADDRESS"` to find its appearances.

For QRVM contract calls, put the contract’s ABI JSON in the working directory as `<QRL address>.json`, using uppercase `Q` followed by lowercase hexadecimal digits. With the contract and holder addresses set, run:

~~~sh
bin/qrlb state --chain qrl --call --calldata "balanceOf($HOLDER)" "$CONTRACT" latest
~~~

## Verification

Run `bash scripts/test-all.sh` to compile the Go test packages and run the QRL regression cases. Legacy upstream integration fixtures are not part of that check. Build and runtime require no Git submodules. The optional goMaker submodule is retained for work on the generator templates.


The fork was tested against a private QRL v2.0 devnet and an archive replay. Tests covered 64-byte addresses and hashes, QRVM contract calls, historical traces and balances, and lookups in a finalized local appearance chunk. Public-network operation and a deployed QRL Unchained Index registry have not been verified. Use `qrlb scrape` to build a local index.

## Provenance and license

This project is derived from [TrueBlocks Core](https://github.com/TrueBlocks/trueblocks-core) and its upstream [chifra CLI](https://github.com/TrueBlocks/trueblocks-chifra). Original work is copyright the TrueBlocks Authors and other holders identified in source notices. QRL v2.0 and QRVM modifications are copyright © 2026 The QRL Developers.

This fork is distributed under the [GNU General Public License, version 3](LICENSE). See TrueBlocks Core for the upstream project’s history and documentation.
