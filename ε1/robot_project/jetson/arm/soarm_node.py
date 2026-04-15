#!/usr/bin/env python3

import rclpy
from rclpy.node import Node
from std_msgs.msg import String
import json

from hylion_soarm import apply_inverse_kinematics


class SoArmNode(Node):
    def __init__(self):
        super().__init__('soarm_node')

        # Publisher
        self.soarm_cmd_pub = self.create_publisher(String, '/hylion/soarm_command', 10)

        # Subscriber
        self.action_json_sub = self.create_subscription(String, '/hylion/action_json', self.action_json_callback, 10)

        self.get_logger().info('SO-ARM Node initialized')

    def action_json_callback(self, msg):
        try:
            action_json = json.loads(msg.data)
            intent = self._get_intent(action_json)
            target_object = self._get_target_object(action_json)
            requires_smolvla = bool(action_json.get("requires_smolvla", False))
            self.get_logger().info(
                f'Received action_json: intent={intent}, target={target_object}, requires_smolvla={requires_smolvla}')

            if intent != "pick_place":
                self.get_logger().info('Ignoring non-pick_place intent')
                return

            if not action_json.get("safety_allowed", True) or action_json.get("state_current") == "EMERGENCY":
                self.get_logger().warning('Safety blocked or EMERGENCY state; publishing stop command')
                self.soarm_cmd_pub.publish(String(data=json.dumps({
                    "type": "stop",
                    "reason": "safety_blocked",
                    "action_id": action_json.get("action_id", "unknown"),
                    "target_object": target_object,
                })))
                return

            command = self.generate_soarm_command(action_json)

            if command:
                json_str = json.dumps(command)
                self.soarm_cmd_pub.publish(String(data=json_str))
                self.get_logger().info(f'Published SO-ARM command: {command.get("type")}')

        except json.JSONDecodeError:
            self.get_logger().error('Failed to parse action JSON')

    def _get_intent(self, action_json):
        intent = action_json.get("intent")
        if isinstance(intent, dict):
            return intent.get("type") or intent.get("name") or "unknown"
        if isinstance(intent, str):
            return intent
        if action_json.get("action"):
            return action_json.get("action")
        if action_json.get("behavior"):
            return action_json.get("behavior")
        return "unknown"

    def _get_target_object(self, action_json):
        target_object = action_json.get("target_object")
        if target_object:
            return target_object
        intent = action_json.get("intent")
        if isinstance(intent, dict):
            return intent.get("target_object") or "unknown"
        return action_json.get("object") or "unknown"

    def _get_so_arm_control(self, action_json):
        motion_cmd = action_json.get("motion_cmd", {})
        if isinstance(motion_cmd, dict):
            so_arm_control = motion_cmd.get("so_arm_control")
            if isinstance(so_arm_control, dict):
                return so_arm_control

        so_arm_control = action_json.get("so_arm_control")
        if isinstance(so_arm_control, dict):
            return so_arm_control

        return {}

    def generate_soarm_command(self, action_json):
        target_object = self._get_target_object(action_json)
        fallback_policy = action_json.get("fallback_policy", "precoded")
        legacy_control = self._get_so_arm_control(action_json)
        fallback_joint_target = legacy_control.get("fallback_joint_target", [0, 90, -90, 0, 0, 0])
        fallback_gripper_effort = legacy_control.get("fallback_gripper_effort", 60)

        if fallback_policy == "smolvla":
            return {
                "type": "pick_place_request",
                "action_id": action_json.get("action_id", "unknown"),
                "target_object": target_object,
                "requires_smolvla": True,
                "requires_bhl": bool(action_json.get("requires_bhl", False)),
                "fallback_policy": fallback_policy,
                "reply_text": action_json.get("reply_text", "")
            }

        if fallback_policy == "inverse_kinematics":
            ik_target = action_json.get("ik_target") or legacy_control.get("ik_target")
            if isinstance(ik_target, dict):
                target_xyz = ik_target.get("position_xyz", [0.3, 0, 0.2])
                target_rpy = ik_target.get("orientation_rpy", [0, 90, 0])
                joint_angles = apply_inverse_kinematics(target_xyz, target_rpy)
                return {
                    "type": "joint_target",
                    "action_id": action_json.get("action_id", "unknown"),
                    "target_object": target_object,
                    "joint_positions_deg": joint_angles,
                    "gripper_effort": fallback_gripper_effort,
                    "fallback_policy": fallback_policy,
                }

        return {
            "type": "joint_target",
            "action_id": action_json.get("action_id", "unknown"),
            "target_object": target_object,
            "joint_positions_deg": fallback_joint_target,
            "gripper_effort": fallback_gripper_effort,
            "fallback_policy": fallback_policy,
        }


def main(args=None):
    rclpy.init(args=args)
    node = SoArmNode()
    rclpy.spin(node)
    node.destroy_node()
    rclpy.shutdown()


if __name__ == '__main__':
    main()
