// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title ASISMasterSafe
/// @notice Isolated 12-owner / 7-signature candidate for audit only.
/// @dev Uses CALL, never DELEGATECALL. No owner or threshold mutation exists.
///      This is not a Safe{Wallet} implementation and is not production-approved.
contract ASISMasterSafe {
    uint256 public constant OWNER_COUNT = 12;
    uint256 public constant THRESHOLD = 7;

    bytes32 private constant DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");
    bytes32 private constant NAME_HASH = keccak256("ASISBUSINESS Master Safe");
    bytes32 private constant VERSION_HASH = keccak256("1");
    bytes32 private constant TRANSACTION_TYPEHASH =
        keccak256("Transaction(uint256 nonce,address to,uint256 value,uint256 gasLimit,bytes32 dataHash)");

    // secp256k1n / 2, enforcing canonical low-s signatures.
    uint256 private constant SECP256K1_HALF_ORDER =
        0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0;

    address[OWNER_COUNT] private _owners;
    mapping(address => bool) private _isOwner;
    uint256 public nonce;
    bool private _entered;

    event TransactionExecuted(
        uint256 indexed nonce,
        address indexed to,
        uint256 value,
        uint256 gasLimit,
        bytes32 dataHash
    );

    error InvalidOwnerCount();
    error InvalidOwner();
    error DuplicateOwner();
    error InvalidSignatureCount();
    error InvalidSignature();
    error UnauthorizedSigner();
    error SignaturesNotStrictlySorted();
    error InvalidDestination();
    error InvalidGasLimit();
    error ReentrantExecution();
    error ExecutionFailed();

    constructor(address[] memory owners_) payable {
        if (owners_.length != OWNER_COUNT) revert InvalidOwnerCount();

        for (uint256 i; i < OWNER_COUNT; ++i) {
            address owner = owners_[i];
            if (owner == address(0)) revert InvalidOwner();
            if (_isOwner[owner]) revert DuplicateOwner();
            _owners[i] = owner;
            _isOwner[owner] = true;
        }
    }

    receive() external payable {}

    function ownerAt(uint256 index) external view returns (address) {
        return _owners[index];
    }

    function isOwner(address account) external view returns (bool) {
        return _isOwner[account];
    }

    function domainSeparator() public view returns (bytes32) {
        return keccak256(
            abi.encode(
                DOMAIN_TYPEHASH,
                NAME_HASH,
                VERSION_HASH,
                block.chainid,
                address(this)
            )
        );
    }

    function transactionDigest(
        address to,
        uint256 value,
        uint256 gasLimit,
        bytes calldata data
    ) external view returns (bytes32) {
        return _transactionDigest(to, value, gasLimit, keccak256(data));
    }

    function _transactionDigest(
        address to,
        uint256 value,
        uint256 gasLimit,
        bytes32 dataHash
    ) private view returns (bytes32) {
        bytes32 structHash = keccak256(
            abi.encode(TRANSACTION_TYPEHASH, nonce, to, value, gasLimit, dataHash)
        );
        return keccak256(abi.encodePacked("\x19\x01", domainSeparator(), structHash));
    }

    /// @notice Executes one explicitly signed CALL after seven distinct owners authorize it.
    /// @dev Signatures must be 65-byte ECDSA signatures ordered by recovered address ascending.
    ///      The nonce update is atomic with the external call: a failed call reverts the nonce.
    function execute(
        address to,
        uint256 value,
        uint256 gasLimit,
        bytes calldata data,
        bytes[] calldata signatures
    ) external returns (bytes memory returnData) {
        if (_entered) revert ReentrantExecution();
        if (to == address(0)) revert InvalidDestination();
        if (gasLimit == 0) revert InvalidGasLimit();
        if (signatures.length != THRESHOLD) revert InvalidSignatureCount();

        _entered = true;

        bytes32 digest = _transactionDigest(to, value, gasLimit, keccak256(data));
        address previous = address(0);

        for (uint256 i; i < THRESHOLD; ++i) {
            address signer = _recover(digest, signatures[i]);
            if (!_isOwner[signer]) revert UnauthorizedSigner();
            if (signer <= previous) revert SignaturesNotStrictlySorted();
            previous = signer;
        }

        uint256 executedNonce = nonce;
        nonce = executedNonce + 1;

        emit TransactionExecuted(executedNonce, to, value, gasLimit, keccak256(data));

        // The target and value are authorized by the seven signatures above.
        // Copy calldata once, then CALL with a zero-sized output area to avoid return-data bombs.
        bytes memory callData = data;
        bool success;
        assembly {
            success := call(gasLimit, to, value, add(callData, 32), mload(callData), 0, 0)
        }
        if (!success) revert ExecutionFailed();

        _entered = false;
        return new bytes(0);
    }

    function _recover(bytes32 digest, bytes calldata signature) private pure returns (address signer) {
        if (signature.length != 65) revert InvalidSignature();

        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly {
            r := calldataload(signature.offset)
            s := calldataload(add(signature.offset, 32))
            v := byte(0, calldataload(add(signature.offset, 64)))
        }

        if (uint256(s) == 0 || uint256(s) > SECP256K1_HALF_ORDER) revert InvalidSignature();
        if (v != 27 && v != 28) revert InvalidSignature();

        signer = ecrecover(digest, v, r, s);
        if (signer == address(0)) revert InvalidSignature();
    }
}
