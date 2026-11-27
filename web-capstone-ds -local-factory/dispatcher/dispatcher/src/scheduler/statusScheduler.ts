import fs from 'node:fs/promises';
import cron from 'node-cron';
import {
  fetchActiveEquipmentIds,
  fetchStatusUpdatesSince,
} from '../db/queries.js';
import { buildStatusSnapshot, hmacSha256 } from '../anonymizer/anonymizer.js';
import { pushStatusSnapshot } from '../push/aiClient.js';
import { logger } from '../utils/logger.js';

const WATERMARK_PATH = process.env.STATUS_WATERMARK_PATH ?? './status_watermark.json';
const LOOKBACK_HOURS = Number(process.env.STATUS_SNAPSHOT_LOOKBACK_HOURS ?? 24);

/** 장비 해시 → 마지막으로 적재한 status_updates time(ISO) */
type WatermarkMap = Record<string, string>;

async function readWatermarks(): Promise<WatermarkMap> {
  try {
    const content = await fs.readFile(WATERMARK_PATH, 'utf-8');
    return JSON.parse(content) as WatermarkMap;
  } catch (err: unknown) {
    if (err instanceof Error && 'code' in err && (err as NodeJS.ErrnoException).code !== 'ENOENT') {
      logger.error({ message: err.message }, 'Error reading status watermark file');
    }
    return {};
  }
}

async function writeWatermarks(watermarks: WatermarkMap): Promise<void> {
  try {
    await fs.writeFile(WATERMARK_PATH, JSON.stringify(watermarks), 'utf-8');
  } catch (err: unknown) {
    const message = err instanceof Error ? err.message : String(err);
    logger.error({ message }, 'Error writing status watermark file');
  }
}

/**
 * 모든 활성 장비의 status_updates를 워터마크 이후로 읽어 AI 서버에 적재한다.
 * LOT 완료 여부와 무관하므로, IDLE/STOP/진행중 장비도 가동률·현재 가동 집계에 반영된다.
 */
export async function pushStatusSnapshots(): Promise<void> {
  const lookbackStart = new Date(Date.now() - LOOKBACK_HOURS * 3600 * 1000).toISOString();
  const watermarks = await readWatermarks();

  const equipmentIds = await fetchActiveEquipmentIds(lookbackStart);
  if (equipmentIds.length === 0) {
    return;
  }

  for (const equipmentId of equipmentIds) {
    const equipmentHash = hmacSha256(equipmentId);
    const since = watermarks[equipmentHash] ?? lookbackStart;

    try {
      const records = await fetchStatusUpdatesSince(equipmentId, since);
      if (records.length === 0) {
        continue;
      }

      const snapshot = buildStatusSnapshot(equipmentId, records);
      const result = await pushStatusSnapshot(snapshot);

      if (result.success) {
        const lastTime = records[records.length - 1].time;
        watermarks[equipmentHash] = lastTime instanceof Date ? lastTime.toISOString() : String(lastTime);
        logger.info({ equipmentHash, count: records.length }, 'Status snapshot dispatched');
      } else {
        logger.warn({ equipmentHash, error: result.error }, 'Status snapshot push failed; watermark not advanced');
      }
    } catch (err: unknown) {
      const message = err instanceof Error ? err.message : String(err);
      logger.error({ equipmentHash, message }, 'Error pushing status snapshot for equipment');
    }
  }

  await writeWatermarks(watermarks);
}

/**
 * Start node-cron scheduler for equipment status snapshots (runs every minute)
 */
export function startStatusScheduler(): void {
  cron.schedule('* * * * *', () => {
    pushStatusSnapshots().catch((err: unknown) => {
      const message = err instanceof Error ? err.message : String(err);
      logger.error({ message }, 'Status snapshot scheduler encountered an error');
    });
  });
  logger.info('Equipment Status Snapshot Scheduler started (1-min interval)');
}
