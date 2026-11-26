import { isOffline, View } from './NetdmTopology/model';
import { isRadioCapable, knownLinkBetween, knownShellFor, PresenceShell } from './netdmNodeTravel';

export type KnownShell = PresenceShell;

export type NearbyDestination = {
  node: string;
  instance: string;
  /** The destination device has a radio interface; it is a capability, not a proven radio link. */
  radio: boolean;
  unavailable: boolean;
};

/** Every known one-hop neighbour of `anchor` with the best link to it, by the one shared link rule. */
const neighboursOf = (view: View, anchor: string): Map<string, ReturnType<typeof knownLinkBetween>> => {
  const neighbours = new Map<string, ReturnType<typeof knownLinkBetween>>();
  for (const link of view.links.values()) {
    if (link.a !== anchor && link.b !== anchor) {
      continue;
    }
    const id = link.a === anchor ? link.b : link.a;
    if (!view.nodes.has(id)) {
      continue;
    }
    neighbours.set(id, knownLinkBetween(view, anchor, id));
  }
  return neighbours;
};

/**
 * Known one-hop targets are suggestions, NOT proof of reachability.
 * Even a usable link still requires Host preview_move and a real move receipt.
 * Unseen nodes, unregistered shells and stale providers never become invented routes.
 * Shells and links are resolved by the one shared rule from netdmNodeTravel.
 */
export const nearbyDestinations = (
  view: View,
  currentNode: string | null,
  services: readonly KnownShell[],
  max = 6,
): NearbyDestination[] => {
  if (!currentNode || !view.nodes.has(currentNode)) {
    return [];
  }
  const targets: NearbyDestination[] = [];
  for (const [nodeId, best] of neighboursOf(view, currentNode)) {
    const target = view.nodes.get(nodeId);
    const shell = knownShellFor(services, nodeId);
    if (!target || !shell || !best) {
      continue;
    }
    targets.push({
      node: nodeId,
      instance: shell.instance,
      radio: isRadioCapable(target),
      unavailable: best.down || target.stale || isOffline(target.flags) || !!shell.stale,
    });
  }
  return targets
    .sort((a, b) => Number(a.unavailable) - Number(b.unavailable) ||
      Number(a.radio) - Number(b.radio) || a.node.localeCompare(b.node, undefined, { numeric: true }))
    .slice(0, Math.max(0, Math.min(12, max)));
};

/** Known adjacent nodes can always be inspected; adjacency does not establish reachability. */
export type NearbyNode = { node: string; radio: boolean; unavailable: boolean };

export const knownAdjacentNodes = (view: View, anchor: string | null, max = 8): NearbyNode[] => {
  const source = anchor ? view.nodes.get(anchor) : undefined;
  if (!source) {
    return [];
  }
  const adjacent: NearbyNode[] = [];
  for (const [id, best] of neighboursOf(view, anchor!)) {
    const node = view.nodes.get(id);
    if (!node || !best) {
      continue;
    }
    adjacent.push({
      node: id,
      radio: isRadioCapable(node),
      unavailable: best.down || source.stale || node.stale || isOffline(source.flags) || isOffline(node.flags),
    });
  }
  return adjacent
    .sort((a, b) => Number(a.unavailable) - Number(b.unavailable) ||
      Number(a.radio) - Number(b.radio) || a.node.localeCompare(b.node, undefined, { numeric: true }))
    .slice(0, Math.max(0, Math.min(12, max)));
};
