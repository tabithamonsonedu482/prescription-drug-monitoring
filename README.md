# Prescription Drug Monitoring System

A privacy-preserving blockchain-based system for monitoring prescription drug dispensing to prevent abuse while maintaining patient privacy.

## Overview

This Clarity smart contract system provides a secure, transparent way to track prescription medications across multiple pharmacies and healthcare providers while maintaining patient confidentiality through cryptographic techniques.

## Key Features

- **Privacy Protection**: Patient identities are protected using hash-based anonymization
- **Abuse Prevention**: Automated detection of suspicious prescription patterns
- **Multi-Provider Support**: Works across different pharmacies and healthcare systems
- **Audit Trail**: Immutable record of all prescription activities
- **Access Control**: Role-based permissions for different types of users

## Architecture

The system consists of two main smart contracts:

1. **prescription-registry.clar**: Main contract for recording and tracking prescriptions
2. **monitoring-system.clar**: Analytics and abuse detection contract

## Smart Contract Features

### Prescription Registry
- Record prescription dispensing events
- Track medication types, quantities, and dispensing dates
- Maintain pharmacy and prescriber information
- Generate anonymized patient identifiers

### Monitoring System
- Analyze prescription patterns for potential abuse
- Flag suspicious activities (multiple prescriptions, excessive quantities)
- Generate reports for healthcare authorities
- Maintain blacklist of flagged prescriptions

## Privacy Model

- Patient data is hashed using Keccak256 for anonymization
- Only authorized medical professionals can access detailed records
- Aggregate statistics available for research purposes
- No direct patient identifiers stored on-chain

## Security Features

- Multi-signature requirements for sensitive operations
- Time-based restrictions on prescription refills
- Automated validation of prescription limits
- Role-based access control for different user types

## Usage

The system is designed for use by:
- Healthcare providers
- Pharmacies
- Regulatory authorities
- Public health officials

## Development

This project uses Clarinet for development and testing of Clarity smart contracts.

### Prerequisites
- Clarinet CLI
- Node.js and npm
- Git

### Setup
```bash
git clone <repository-url>
cd prescription-drug-monitoring
clarinet check
npm install
npm test
```

## License

This project is open source and available under the MIT License.

## Contributing

Contributions are welcome! Please read our contributing guidelines and submit pull requests for any improvements.

## Support

For questions or support, please open an issue in this repository.