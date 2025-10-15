# Decentralized Sports Betting Platform

## Overview

A revolutionary peer-to-peer sports betting platform with oracle-based settlements, liquidity pools replacing traditional bookmakers, and transparent odds calculation, disrupting the centralized sports betting industry.

## The Problem

The global sports betting market, worth $150B+ annually, is dominated by centralized bookmakers with house edges of 5-10%, creating significant friction and unfair advantages. Traditional platforms control odds, limit winning players, and extract excessive profits while providing limited transparency to bettors.

## Our Solution

This decentralized sports betting platform provides:

- **Peer-to-Peer Betting**: Direct wagering between users without centralized bookmakers
- **Transparent Odds**: Community-driven odds calculation based on actual market activity
- **Oracle-Based Settlement**: Automated payouts using verified sports data feeds
- **Liquidity Pools**: Shared betting pools with proportional payouts
- **Fair Play Guarantee**: Blockchain-enforced rules with no arbitrary limitations

## Real-World Context

While traditional sportsbooks like DraftKings generate $2B+ revenue annually and Augur facilitates prediction markets, our platform combines the best of both worlds with decentralized infrastructure and transparent, community-driven betting mechanisms.

## Core Features

### Betting Pool Manager
- Dynamic betting pool creation for sporting events
- Market-driven odds calculation based on betting activity
- Automated bet placement and position tracking
- Liquidity management and pool balancing
- Fair payout distribution mechanisms

### Oracle Settlement Engine
- Multi-source sports data verification
- Automated result confirmation and payout triggers
- Dispute resolution for contested outcomes
- Oracle reward distribution system
- Settlement accuracy tracking

## Smart Contracts

### 1. Betting Pool Manager (`betting-pool-manager.clar`)
Manages betting pools, odds calculation, bet placement, and ensures fair distribution of winnings.

### 2. Oracle Settlement Engine (`oracle-settlement-engine.clar`)
Handles automated settlements using verified sports data, manages disputes, and ensures accurate payouts.

## Technology Stack

- **Blockchain**: Stacks (Bitcoin Layer 2)
- **Smart Contracts**: Clarity
- **Development Framework**: Clarinet
- **Data Sources**: Decentralized Oracle Network

## Market Impact

**Business Value:**
- Addresses $150B+ global sports betting market
- Eliminates house edge advantages of traditional bookmakers
- Creates transparent, community-driven betting environment
- Reduces costs through automated settlements

**Bettor Benefits:**
- Fair odds without house manipulation
- No arbitrary betting limits or account restrictions
- Transparent settlement process
- Community-driven dispute resolution

## Getting Started

### Prerequisites
- Clarinet CLI installed
- Node.js and npm
- Git

### Installation
```bash
git clone <repository-url>
cd decentralized-sports-betting
npm install
```

### Development
```bash
# Check contract syntax
clarinet check

# Run tests
npm test

# Deploy to testnet
clarinet deploy --testnet
```

## Contributing

We welcome contributions from the community. Please read our contributing guidelines and submit pull requests for any improvements.

## License

This project is open source and available under the MIT License.

## Contact

For questions or support, please open an issue in this repository.