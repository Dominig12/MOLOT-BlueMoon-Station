import { BooleanLike } from 'common/react';

/**
 * Wire shapes of acknowledged shell replies, as delivered by the Host. No optimistic network state,
 * timers, retries or commands are derived here: the window only renders what it was sent.
 */
export type DeviceRecord = { name: string; value: string };
export type DeviceEntry = {
  id: number;
  line: string;
  pending: BooleanLike;
  status: string | null;
  error: string | null;
  records: DeviceRecord[][];
  delivery?: {
    state: 'queued' | 'applied' | 'delivered' | 'rejected' | 'not_delivered' | 'unknown';
    operation: string;
    instance: string;
    reason?: string | null;
  } | null;
};
