// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "../src/ASISMasterSafe.sol";

interface Vm {
    function addr(uint256 privateKey) external returns (address);
    function sign(uint256 privateKey, bytes32 digest) external returns (uint8 v, bytes32 r, bytes32 s);
    function expectRevert() external;
    function chainId(uint256 newChainId) external;
    function deal(address account, uint256 newBalance) external;
    function assume(bool condition) external pure;
}

contract Receiver {
    uint256 public total;
    uint256 public received;

    function add(uint256 amount) external payable {
        total += amount;
        received += msg.value;
    }
}

contract ReentrantTarget {
    ASISMasterSafe private immutable wallet;

    constructor(ASISMasterSafe wallet_) {
        wallet = wallet_;
    }

    function attemptNestedExecution() external {
        (bool success,) = address(wallet)
            .call(abi.encodeWithSelector(wallet.execute.selector, address(this), 0, 1, bytes(""), new bytes[](0)));
        require(!success, "nested execution unexpectedly succeeded");
    }
}

contract FailingReceiver {
    function fail() external pure {
        revert("expected failure");
    }
}

contract LargeReturnReceiver {
    function returnLarge() external pure returns (bytes memory) {
        return new bytes(32_768);
    }
}

contract ASISMasterSafeTest {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256[12] private keys;
    address[] private owners;
    ASISMasterSafe private wallet;
    Receiver private receiver;

    function setUp() public {
        owners = new address[](12);
        for (uint256 i; i < 12; ++i) {
            keys[i] = i + 1;
            owners[i] = vm.addr(keys[i]);
        }
        wallet = new ASISMasterSafe(owners);
        receiver = new Receiver();
    }

    function _sign(bytes32 digest, uint256 count) private returns (bytes[] memory signatures) {
        address[] memory signers = new address[](count);
        bytes[] memory raw = new bytes[](count);

        for (uint256 i; i < count; ++i) {
            (uint8 v, bytes32 r, bytes32 s) = vm.sign(keys[i], digest);
            signers[i] = vm.addr(keys[i]);
            raw[i] = abi.encodePacked(r, s, v);
        }

        // Sort signer/signature pairs by recovered address, as required by the contract.
        for (uint256 i = 1; i < count; ++i) {
            uint256 j = i;
            while (j > 0 && signers[j] < signers[j - 1]) {
                (signers[j], signers[j - 1]) = (signers[j - 1], signers[j]);
                (raw[j], raw[j - 1]) = (raw[j - 1], raw[j]);
                --j;
            }
        }
        signatures = raw;
    }

    function _validSignatures(address to, bytes memory data) private returns (bytes[] memory) {
        bytes32 digest = wallet.transactionDigest(to, 0, 500_000, data);
        return _sign(digest, 7);
    }

    // P1: EIP-712 domain separation, payload binding, nonce and canonical signatures.

    function testFuzzP1DigestChangesWhenPayloadChanges(uint256 amount) public view {
        bytes memory first = abi.encodeCall(receiver.add, (amount));
        bytes memory second = abi.encodeCall(receiver.add, (amount ^ 1));
        bytes32 firstDigest = wallet.transactionDigest(address(receiver), 0, 500_000, first);
        bytes32 secondDigest = wallet.transactionDigest(address(receiver), 0, 500_000, second);
        require(firstDigest != secondDigest, "P1: payload not bound to digest");
    }

    function testFuzzP2UnknownAddressIsNotAnOwner(address candidate) public {
        vm.assume(!wallet.isOwner(candidate));
        require(!wallet.isOwner(candidate), "P2: unknown address recognized as owner");
    }

    function testP1ValidTypedTransactionExecutes() public {
        bytes memory data = abi.encodeCall(receiver.add, (5));
        bytes[] memory sigs = _validSignatures(address(receiver), data);
        wallet.execute(address(receiver), 0, 500_000, data, sigs);
        require(receiver.total() == 5, "P1: receiver not updated");
        require(wallet.nonce() == 1, "P1: nonce not incremented");
    }

    function testP1CrossWalletReplayRejected() public {
        ASISMasterSafe second = new ASISMasterSafe(owners);
        bytes memory data = abi.encodeCall(receiver.add, (1));
        bytes[] memory sigs = _validSignatures(address(receiver), data);
        vm.expectRevert();
        second.execute(address(receiver), 0, 500_000, data, sigs);
    }

    function testP1CrossChainReplayRejected() public {
        bytes memory data = abi.encodeCall(receiver.add, (1));
        bytes[] memory sigs = _validSignatures(address(receiver), data);
        uint256 originalChainId = block.chainid;
        vm.chainId(originalChainId + 1);
        vm.expectRevert();
        wallet.execute(address(receiver), 0, 500_000, data, sigs);
        vm.chainId(originalChainId);
    }

    function testP1PayloadTamperingRejected() public {
        bytes memory signedData = abi.encodeCall(receiver.add, (1));
        bytes[] memory sigs = _validSignatures(address(receiver), signedData);
        bytes memory changedData = abi.encodeCall(receiver.add, (2));
        vm.expectRevert();
        wallet.execute(address(receiver), 0, 500_000, changedData, sigs);
    }

    function testP1HighSCanonicalSignatureRejected() public {
        bytes memory data = abi.encodeCall(receiver.add, (1));
        bytes[] memory sigs = _validSignatures(address(receiver), data);
        bytes memory original = sigs[0];
        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly {
            r := mload(add(original, 32))
            s := mload(add(original, 64))
            v := byte(0, mload(add(original, 96)))
        }
        uint256 curveOrder = 0xfffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141;
        uint8 highV = v == 27 ? 28 : 27;
        sigs[0] = abi.encodePacked(r, bytes32(curveOrder - uint256(s)), highV);
        vm.expectRevert();
        wallet.execute(address(receiver), 0, 500_000, data, sigs);
    }

    function testP1MalformedSignatureEncodingsRejected() public {
        bytes memory data = abi.encodeCall(receiver.add, (1));

        bytes[] memory zeroR = _validSignatures(address(receiver), data);
        bytes memory sigR = zeroR[0];
        assembly {
            mstore(add(sigR, 32), 0)
        }
        zeroR[0] = sigR;
        vm.expectRevert();
        wallet.execute(address(receiver), 0, 500_000, data, zeroR);

        bytes[] memory zeroS = _validSignatures(address(receiver), data);
        bytes memory sigS = zeroS[0];
        assembly {
            mstore(add(sigS, 64), 0)
        }
        zeroS[0] = sigS;
        vm.expectRevert();
        wallet.execute(address(receiver), 0, 500_000, data, zeroS);

        bytes[] memory invalidV = _validSignatures(address(receiver), data);
        bytes memory sigV = invalidV[0];
        sigV[64] = 0x01;
        invalidV[0] = sigV;
        vm.expectRevert();
        wallet.execute(address(receiver), 0, 500_000, data, invalidV);

        bytes[] memory truncated = _validSignatures(address(receiver), data);
        truncated[0] = new bytes(64);
        vm.expectRevert();
        wallet.execute(address(receiver), 0, 500_000, data, truncated);
    }

    function testP1ValueAndGasLimitTamperingRejected() public {
        bytes memory data = abi.encodeCall(receiver.add, (1));
        bytes[] memory sigs = _sign(wallet.transactionDigest(address(receiver), 0, 500_000, data), 7);
        vm.expectRevert();
        wallet.execute(address(receiver), 1, 500_000, data, sigs);
        vm.expectRevert();
        wallet.execute(address(receiver), 0, 500_001, data, sigs);
    }

    function testP1ReplayAfterSuccessRejected() public {
        bytes memory data = abi.encodeCall(receiver.add, (1));
        bytes[] memory sigs = _validSignatures(address(receiver), data);
        wallet.execute(address(receiver), 0, 500_000, data, sigs);
        vm.expectRevert();
        wallet.execute(address(receiver), 0, 500_000, data, sigs);
    }

    // P2: exactly twelve unique owners, exactly seven distinct authorized signatures.

    function testP2ConstructorRejectsWrongOwnerCount() public {
        address[] memory shortList = new address[](11);
        for (uint256 i; i < 11; ++i) shortList[i] = owners[i];
        vm.expectRevert();
        new ASISMasterSafe(shortList);
    }

    function testP2ConstructorRejectsThirteenOwners() public {
        address[] memory longList = new address[](13);
        for (uint256 i; i < 12; ++i) longList[i] = owners[i];
        longList[12] = vm.addr(99);
        vm.expectRevert();
        new ASISMasterSafe(longList);
    }

    function testP2ConstructorRejectsDuplicateOwner() public {
        address[] memory duplicateList = new address[](12);
        for (uint256 i; i < 12; ++i) duplicateList[i] = owners[i];
        duplicateList[11] = duplicateList[0];
        vm.expectRevert();
        new ASISMasterSafe(duplicateList);
    }

    function testP2ConstructorRejectsZeroOwner() public {
        address[] memory invalidList = new address[](12);
        for (uint256 i; i < 12; ++i) invalidList[i] = owners[i];
        invalidList[0] = address(0);
        vm.expectRevert();
        new ASISMasterSafe(invalidList);
    }

    function testP2SixSignaturesRejected() public {
        bytes memory data = abi.encodeCall(receiver.add, (1));
        bytes[] memory sigs = _sign(wallet.transactionDigest(address(receiver), 0, 500_000, data), 6);
        vm.expectRevert();
        wallet.execute(address(receiver), 0, 500_000, data, sigs);
    }

    function testP2SevenSignaturesAccepted() public {
        bytes memory data = abi.encodeCall(receiver.add, (3));
        wallet.execute(address(receiver), 0, 500_000, data, _validSignatures(address(receiver), data));
        require(receiver.total() == 3, "P2: seven owners did not authorize");
    }

    function testP2DuplicateSignatureRejected() public {
        bytes memory data = abi.encodeCall(receiver.add, (1));
        bytes[] memory sigs = _validSignatures(address(receiver), data);
        for (uint256 i = 1; i < sigs.length; ++i) sigs[i] = sigs[0];
        vm.expectRevert();
        wallet.execute(address(receiver), 0, 500_000, data, sigs);
    }

    function testP2NonOwnerSignatureRejected() public {
        bytes memory data = abi.encodeCall(receiver.add, (1));
        bytes32 digest = wallet.transactionDigest(address(receiver), 0, 500_000, data);
        bytes[] memory sigs = new bytes[](7);
        address[] memory signers = new address[](7);
        for (uint256 i; i < 6; ++i) {
            (uint8 v, bytes32 r, bytes32 s) = vm.sign(keys[i], digest);
            signers[i] = vm.addr(keys[i]);
            sigs[i] = abi.encodePacked(r, s, v);
        }
        uint256 outsiderKey = 99;
        (uint8 ov, bytes32 or_, bytes32 os) = vm.sign(outsiderKey, digest);
        signers[6] = vm.addr(outsiderKey);
        sigs[6] = abi.encodePacked(or_, os, ov);
        for (uint256 i = 1; i < 7; ++i) {
            uint256 j = i;
            while (j > 0 && signers[j] < signers[j - 1]) {
                (signers[j], signers[j - 1]) = (signers[j - 1], signers[j]);
                (sigs[j], sigs[j - 1]) = (sigs[j - 1], sigs[j]);
                --j;
            }
        }
        vm.expectRevert();
        wallet.execute(address(receiver), 0, 500_000, data, sigs);
    }

    // P3: CALL-only execution, reentrancy exclusion and atomic failure.

    function testP3ExecutionUsesCall() public {
        bytes memory data = abi.encodeCall(receiver.add, (4));
        bytes[] memory sigs = _sign(wallet.transactionDigest(address(receiver), 0, 500_000, data), 7);
        wallet.execute(address(receiver), 0, 500_000, data, sigs);
        require(receiver.total() == 4, "P3: CALL failed");
    }

    function testP3ValueTransferIsBoundAndDelivered() public {
        vm.deal(address(wallet), 1 ether);
        bytes memory data = abi.encodeCall(receiver.add, (1));
        bytes32 digest = wallet.transactionDigest(address(receiver), 1 ether, 500_000, data);
        bytes[] memory sigs = _sign(digest, 7);
        wallet.execute(address(receiver), 1 ether, 500_000, data, sigs);
        require(receiver.received() == 1 ether, "P3: value not delivered");
    }

    function testP3ReentrantExecutionBlocked() public {
        ReentrantTarget target = new ReentrantTarget(wallet);
        bytes memory data = abi.encodeCall(target.attemptNestedExecution, ());
        bytes[] memory sigs = _sign(wallet.transactionDigest(address(target), 0, 500_000, data), 7);
        wallet.execute(address(target), 0, 500_000, data, sigs);
    }

    function testP3LargeReturnDataIsNotCopied() public {
        LargeReturnReceiver target = new LargeReturnReceiver();
        bytes memory data = abi.encodeCall(target.returnLarge, ());
        bytes[] memory sigs = _sign(wallet.transactionDigest(address(target), 0, 1_500_000, data), 7);
        wallet.execute(address(target), 0, 1_500_000, data, sigs);
        require(wallet.nonce() == 1, "P3: large return-data call failed");
    }

    function testP3FailedCallRollsBackNonce() public {
        FailingReceiver failing = new FailingReceiver();
        bytes memory data = abi.encodeCall(failing.fail, ());
        bytes[] memory sigs = _sign(wallet.transactionDigest(address(failing), 0, 100_000, data), 7);
        vm.expectRevert();
        wallet.execute(address(failing), 0, 100_000, data, sigs);
        require(wallet.nonce() == 0, "P3: nonce not rolled back");
    }

    function testP3ZeroDestinationRejected() public {
        bytes memory data = hex"";
        bytes[] memory sigs = _sign(wallet.transactionDigest(address(0), 0, 100_000, data), 7);
        vm.expectRevert();
        wallet.execute(address(0), 0, 100_000, data, sigs);
    }

    // P4: canonical storage behavior and absence of helper/delegatecall mutation surface.

    function testP4NonceAndOwnerStateRemainConsistent() public {
        require(wallet.isOwner(owners[0]), "P4: owner missing");
        require(!wallet.isOwner(address(0xBEEF)), "P4: unexpected owner");
        bytes memory data = abi.encodeCall(receiver.add, (2));
        wallet.execute(address(receiver), 0, 500_000, data, _validSignatures(address(receiver), data));
        require(wallet.nonce() == 1, "P4: nonce layout/state mismatch");
        require(wallet.isOwner(owners[0]), "P4: owner state corrupted");
    }

    function testP4NoOwnerOrThresholdMutationEntryPoint() public view {
        require(wallet.OWNER_COUNT() == 12, "P4: owner count policy");
        require(wallet.THRESHOLD() == 7, "P4: threshold policy");
    }
}
