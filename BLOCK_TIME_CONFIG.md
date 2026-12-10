# QRL block time configuration

Set `blockTime` in the chain’s section of `qblocks.toml` to the network’s `SECONDS_PER_SLOT`. The current Qrysm mainnet preset uses 60-second slots and 128 slots per epoch. On a deployed network, verify the actual setting through its consensus config or the beacon node’s `/qrl/v1/config/spec` response. [Qrysm mainnet preset](https://github.com/theQRL/qrysm/blob/main/config/params/mainnet_config.go)

```toml
[chains.qrl]
blockTime = 60.0

# Private devnet configured with six-second slots.
[chains.qrl-local]
blockTime = 6.0
```

Keep the rest of the chain configuration, including the RPC provider and chain ID. The setting is used for time-based estimates. Missed slots can make the observed interval between blocks longer. See the [archive node guide](ARCHIVE-NODE.md#5-configure-qblocks-and-build-the-index) for the full chain entry.
