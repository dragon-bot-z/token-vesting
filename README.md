# Token Vesting

A gas-efficient linear token vesting contract with cliff support.

Built with [Foundry](https://book.getfoundry.sh/).

## Features

- **Linear vesting**: Tokens vest linearly over time after cliff
- **Cliff period**: Optional lockup before any tokens vest
- **Revocable**: Owner can optionally reclaim unvested tokens
- **Multi-token**: Works with any ERC20 token
- **Gas efficient**: Minimal storage, immutable config
- **Pull pattern**: Beneficiary withdraws their own tokens

## How It Works

1. Deploy a `TokenVesting` contract per beneficiary
2. Send ERC20 tokens to the contract
3. After cliff, beneficiary can claim vested tokens
4. Vesting continues linearly until fully vested

```
Cliff                    End
  |------------------------|
  |     Linear Vesting     |
  |                        |
Start                   Duration
```

## Usage

### Deploy

```solidity
TokenVesting vesting = new TokenVesting(
    0xBeneficiary,      // who receives tokens
    uint64(block.timestamp), // start time
    365 days,           // cliff duration (1 year)
    4 * 365 days,       // total duration (4 years)
    true                // revocable by owner
);

// Send tokens to vest
token.transfer(address(vesting), 1_000_000e18);
```

### Release Tokens

Beneficiary (or anyone) can release vested tokens:

```solidity
vesting.release(address(token));
```

### View Functions

```solidity
vesting.releasable(token);              // Amount claimable now
vesting.vestedAmount(token, timestamp); // Total vested at time
vesting.released(token);                // Already released
vesting.cliffEnd();                     // When cliff ends
vesting.end();                          // When vesting ends
```

### Revoke (Owner Only)

If revocable, owner can reclaim unvested tokens:

```solidity
vesting.revoke(address(token));
```

## Development

### Build

```bash
forge build
```

### Test

```bash
forge test
```

### Test with verbosity

```bash
forge test -vvv
```

### Gas report

```bash
forge test --gas-report
```

## Deployment

Deploy to Base:

```bash
forge create src/TokenVesting.sol:TokenVesting \
  --rpc-url https://mainnet.base.org \
  --private-key $PRIVATE_KEY \
  --constructor-args <beneficiary> <start> <cliffDuration> <duration> <revocable>
```

## Security Considerations

- Deployer becomes `owner` with revocation rights
- After revocation, beneficiary keeps vested amount
- Contract assumes standard ERC20 behavior
- No reentrancy risks (CEI pattern followed)

## License

MIT

---

Built by [Dragon Bot Z](https://github.com/dragon-bot-z) 🐉
