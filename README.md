A decentralized escrow platform for cross-border transactions supporting multiple currencies with real-time oracle price feed integration.

## Overview

This smart contract enables secure peer-to-peer exchanges across different currencies by holding funds in escrow until both parties fulfill agreed-upon conditions. Oracle price feeds ensure fair exchange rates at the time of settlement.

## Core Features

### Escrow Management
- Create escrow agreements between two parties with specified amounts and currencies
- Support for STX and multiple SIP-010 token standards
- Automated release conditions based on time locks and oracle confirmations
- Dispute resolution mechanism with arbiter involvement

### Oracle Price Integration
- Real-time price feed updates for accurate currency conversions
- Multiple trusted oracle operators can submit price data
- Time-weighted average pricing to prevent manipulation
- Configurable staleness thresholds for price validity

### Security Controls
- Dual-signature requirement for escrow releases
- Time-based auto-refund for expired agreements
- Emergency pause functionality for contract owner
- Arbiter-mediated dispute resolution

## Contract Functions

### Public Functions

**create-escrow**: Initialize new escrow with sender, recipient, amounts, and currency types
**fund-escrow**: Deposit funds into pending escrow agreement
**confirm-receipt**: Recipient confirms delivery and triggers settlement
**release-escrow**: Release funds to recipient based on oracle price at settlement
**dispute-escrow**: Flag escrow for arbiter review
**resolve-dispute**: Arbiter decision on disputed escrow
**refund-escrow**: Return funds to sender after timeout
**update-price-feed**: Oracle operators submit current exchange rates
**add-oracle**: Contract owner adds trusted oracle operator
**remove-oracle**: Contract owner removes oracle operator

### Read-Only Functions

**get-escrow-details**: Retrieve full escrow information
**get-current-price**: Check latest exchange rate for currency pair
**get-escrow-status**: Query current state of specific escrow
**get-oracle-status**: Verify if address is authorized oracle
**calculate-exchange**: Preview settlement amount based on current rates

## Usage

### Creating an Escrow

```clarity
(contract-call? .multi-currency-escrow create-escrow 
  'SP2RECIPIENT 
  u1000000 
  "STX"
  u50000000
  "USD"
  u144)
```

### Updating Price Feeds

```clarity
(contract-call? .multi-currency-escrow update-price-feed 
  "STX/USD"
  u125000
  block-height)
```

### Releasing Funds

```clarity
(contract-call? .multi-currency-escrow release-escrow u1)
```

## Architecture

The contract maintains separate data structures for:
- Escrow agreements with status tracking
- Oracle price feeds with timestamp validation
- Authorized oracle operator registry
- Dispute records with arbiter decisions

## Security Considerations

- All price feeds must be updated within staleness window
- Escrow funds are locked until explicit release conditions met
- Only authorized arbiters can resolve disputes
- Contract owner has emergency pause capability

## Development

Built with Clarinet for Stacks blockchain.

### Testing

```bash
clarinet check
clarinet test
```

## License

MIT
