
A decentralized pay-per-task system built on Stacks blockchain using Clarity smart contracts. This platform enables automatic payment release upon task validation, eliminating intermediaries and ensuring transparent, trustless microjob transactions.

## Overview

The Microjob Platform smart contract manages the complete lifecycle of microtasks including posting jobs, accepting tasks, submitting work, validating completion, and releasing payments. All operations are secured on-chain with built-in dispute resolution mechanisms.

## Core Features

- **Task Creation**: Employers post tasks with detailed requirements and locked payment amounts
- **Task Acceptance**: Workers claim available tasks with automatic status tracking
- **Work Submission**: Workers submit proof of completion with timestamps
- **Validation System**: Employers verify submitted work within defined timeframes
- **Automatic Payment Release**: STX payments automatically transfer upon successful validation
- **Dispute Resolution**: Built-in arbitration system for contested tasks
- **Reputation Tracking**: On-chain reputation scores for both employers and workers
- **Fee Management**: Transparent platform fee collection and distribution

## How It Works

1. **Employer Posts Task**: Creates a task with description, payment amount, and deadline
2. **Payment Lock**: Employer's STX is locked in the contract escrow
3. **Worker Claims Task**: Available workers accept tasks they can complete
4. **Work Submission**: Worker submits completed work with proof
5. **Validation**: Employer reviews and approves/rejects within validation window
6. **Payment Release**: Upon approval, STX automatically transfers to worker
7. **Reputation Update**: Both parties receive reputation score updates

## Contract Functions

### Task Management
- `create-task`: Post a new microtask with payment
- `cancel-task`: Cancel tasks before acceptance
- `accept-task`: Claim available tasks
- `submit-work`: Submit completed work for validation
- `validate-work`: Approve or reject submitted work
- `claim-payment`: Withdraw earnings after validation

### Dispute Resolution
- `raise-dispute`: Contest a rejection decision
- `resolve-dispute`: Arbitrator makes final decision
- `auto-resolve`: Automatic resolution after timeout periods

### Platform Administration
- `update-platform-fee`: Adjust service fee percentage
- `withdraw-platform-fees`: Collect accumulated fees
- `set-arbitrator`: Assign dispute resolution authority

## Technical Specifications

- **Language**: Clarity (Stacks blockchain)
- **Payment Token**: STX
- **Task States**: open, accepted, submitted, completed, disputed, cancelled
- **Validation Period**: 3 days default
- **Auto-resolution Period**: 7 days for disputes
- **Platform Fee**: 2.5% of task payment

## Security Features

- Escrow-based payment protection
- Time-locked validation windows
- Multi-signature dispute resolution
- Reentrancy protection through Clarity design
- Immutable task records

## Getting Started

### Prerequisites
- Clarinet CLI installed
- Basic understanding of Clarity smart contracts
- Stacks wallet for testing

### Installation

```bash
# Clone or navigate to project
cd microjob-platform

# Check contract syntax
clarinet check

# Run tests
npm test
```

### Deployment

```bash
# Deploy to testnet
clarinet deploy --testnet

# Deploy to mainnet
clarinet deploy --mainnet
```

## Usage Examples

### Creating a Task
```clarity
(contract-call? .microjob-platform create-task 
  u"Write 500-word article about blockchain" 
  u1000000 
  u86400)
```

### Accepting a Task
```clarity
(contract-call? .microjob-platform accept-task u1)
```

### Submitting Work
```clarity
(contract-call? .microjob-platform submit-work 
  u1 
  u"ipfs://QmXyz123")
```

## Development

Built with Clarinet development environment following best practices for Clarity smart contract development.

## License

MIT License

## Support

For issues or questions, please refer to the project documentation or submit an issue on the repository.
