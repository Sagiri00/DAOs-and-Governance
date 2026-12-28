// SPDX-License-Identifier: MIT

pragma solidity 0.8.24;

import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";
import {Governor} from "@openzeppelin/contracts/governance/Governor.sol";
import {TimeLock} from "src/TimeLock.sol";
import {MyGovernor} from "src/MyGovernor.sol";
import {GovToken} from "src/GovToken.sol";
import {Box} from "src/Box.sol";
import {Test, console} from "forge-std/Test.sol";

contract MyGovernorTest is Test {
    TimeLock public timeLock;
    MyGovernor public myGovernor;
    GovToken public govToken;
    Box public box;

    address[] public proposers;
    address[] public executors;
    address public user = makeAddr("USER");

    uint256[] values;
    bytes[] calldatas;
    address[] targets;

    uint256 public constant MIN_DELAY = 3600; // 1 hour
    uint256 public constant INITIAL_SUPPLY = 100 ether;
    uint256 public constant VOTING_DELAY = 1; // 1 block
    uint256 public constant VOTING_PERIOD = 50400; // 1 week

    function setUp() public {
        govToken = new GovToken();
        govToken.mint(user, INITIAL_SUPPLY);

        vm.startPrank(user);
        govToken.delegate(user);
        timeLock = new TimeLock(MIN_DELAY, proposers, executors);
        myGovernor = new MyGovernor(govToken, timeLock);

        bytes32 proposerRole = timeLock.PROPOSER_ROLE();
        bytes32 executorRole = timeLock.EXECUTOR_ROLE();
        bytes32 adminRole = timeLock.TIMELOCK_ADMIN_ROLE();

        timeLock.grantRole(proposerRole, address(myGovernor));
        timeLock.grantRole(executorRole, address(0));
        timeLock.revokeRole(adminRole, user);
        vm.stopPrank();

        box = new Box();
        box.transferOwnership(address(timeLock));
    }

    function testCantTranserOwnershipWithoutGovernance() public {
        vm.expectRevert();
        box.store(1);
    }

    function testGovernanceUpdateTest() public {
        uint256 valueToStore = 888;

        string memory description = "Proposal #1: Store 888 in the Box";
        bytes memory encodedFunctionCall = abi.encodeWithSignature("store(uint256)", valueToStore);

        values.push(0);
        calldatas.push(encodedFunctionCall);
        targets.push(address(box));

        uint256 proposalId = myGovernor.propose(targets, values, calldatas, description);

        // view the state of the proposal
        console.log("Proposal State: ", uint256(myGovernor.state(proposalId)));

        // Time travel to the start of the voting period
        vm.warp(block.timestamp + VOTING_DELAY + 1);
        vm.roll(block.number + VOTING_DELAY + 1);

        console.log("Proposal State: ", uint256(myGovernor.state(proposalId)));

        // Vote
        string memory voteReason = "Final Module before Security Audit";
        uint8 voteStatus = 1; // 0 = Against, 1 = For, 2 = Abstain
        vm.prank(user);
        myGovernor.castVoteWithReason(proposalId, voteStatus, voteReason);

        vm.warp(block.timestamp + VOTING_PERIOD + 1);
        vm.roll(block.number + VOTING_PERIOD + 1);

        // Check the state of the proposal
        uint256 snapshot = myGovernor.proposalSnapshot(proposalId);
        (uint256 againstVotes, uint256 forVotes, uint256 abstainVotes) = myGovernor.proposalVotes(proposalId);
        uint256 quorumNeeded = myGovernor.quorum(snapshot);

        console.log("forVotes:", forVotes);
        console.log("quorumNeeded:", quorumNeeded);
        console.log("state:", uint256(myGovernor.state(proposalId)));

        // Queue the proposal
        bytes32 descriptionHash = keccak256(abi.encodePacked(description));
        myGovernor.queue(targets, values, calldatas, descriptionHash);

        vm.warp(block.timestamp + MIN_DELAY + 1);
        vm.roll(block.number + MIN_DELAY + 1);

        // Execute the proposal
        myGovernor.execute(targets, values, calldatas, descriptionHash);

        console.log("Box number is: ", box.getNumber());
        assert(box.getNumber() == valueToStore);
    }
}
