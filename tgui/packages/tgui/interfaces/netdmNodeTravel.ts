import { hasRadio, isOffline, linkId, View, ViewLink, ViewNode } from './NetdmTopology/model';

export type PresenceShell = {
  node: string;
  type: string;
  instance: string;
  stale?: number | boolean;
};

export type NodeTravelChoice = {
  state: 'here' | 'unknown' | 'offline' | 'no_shell' | 'stale' | 'ready';
  /** The actual registered network.shell instance, never a node-derived guess. */
  instance: string | null;
};

/** One rule for every known service and link lookup in the player network window: prefer fresh/working over
 * stale/broken, prefer a wired medium over radio, then the shortest stable identifier. The helpers below are
 * the only implementations; the node panel and the nearby-destination panel must not grow their own rules.
 */
const compareShells = (left: PresenceShell, right: PresenceShell) =>
  Number(!!left.stale) - Number(!!right.stale) || left.instance.length - right.instance.length ||
  left.instance.localeCompare(right.instance, undefined, { numeric: true });

/** The one `network.shell` this operator knows on a node, fresh before stale and short before long. */
export const knownShellFor = (
  services: readonly PresenceShell[],
  node: string | null,
): PresenceShell | null => {
  if (!node) {
    return null;
  }
  const shells = services.filter(service => service.type === 'network.shell' && service.node === node);
  if (!shells.length) {
    return null;
  }
  return [...shells].sort(compareShells)[0];
};

/** Link preference: a live link before a silent one, then a wire before radio, then the stable id. */
const compareLinks = (left: ViewLink, right: ViewLink) =>
  Number(left.down) - Number(right.down) || Number(left.radio) - Number(right.radio) ||
  left.id.localeCompare(right.id, undefined, { numeric: true });

/** The one link between two known nodes, by the same rule; null when the operator knows none. */
export const knownLinkBetween = (view: View, a: string, b: string): ViewLink | null => {
  const candidates = [
    view.links.get(linkId(a, b, false, false)),
    view.links.get(linkId(a, b, true, false)),
    view.links.get(linkId(a, b, false, true)),
  ].filter((link): link is ViewLink => !!link);
  if (!candidates.length) {
    return null;
  }
  return candidates.sort(compareLinks)[0];
};

/** A node carries a radio interface; this is never proof that a radio route exists right now. */
export const isRadioCapable = (node: ViewNode | undefined | null): boolean =>
  !!node && hasRadio(node.flags);

/**
 * Translate the selected known node into a possible destination for preview_move.
 * This is NOT a connectivity or access check. Only Host can confirm a valid route.
 * Do not leak undiscovered services or infer a shell from the node ID.
 */
export const nodeTravelChoice = (
  view: View,
  selected: string | null,
  current: string | null,
  services: readonly PresenceShell[],
): NodeTravelChoice => {
  if (!selected || !view.nodes.has(selected)) {
    return { state: 'unknown', instance: null };
  }
  if (selected === current) {
    return { state: 'here', instance: null };
  }
  const node = view.nodes.get(selected)!;
  // Stale knowledge is not a power state: the node may be fine, but this window cannot vouch for it.
  if (node.stale) {
    return { state: 'stale', instance: null };
  }
  if (isOffline(node.flags)) {
    return { state: 'offline', instance: null };
  }
  const shell = knownShellFor(services, selected);
  if (!shell) {
    return { state: 'no_shell', instance: null };
  }
  if (shell.stale) {
    return { state: 'stale', instance: null };
  }
  return { state: 'ready', instance: shell.instance };
};

export const isSelectedPreview = (choice: NodeTravelChoice, preview: {
  target?: string | null;
  status?: string | null;
} | null): boolean =>
  choice.state === 'ready' && !!preview && choice.instance === preview.target &&
  preview.status === 'ready';
