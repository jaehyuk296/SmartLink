import cron from 'node-cron';
import {
  fetchPendingLots,
  fetchLotRecordsCursor,
  fetchLotSummary,
  fetchOracleAnalysis,
  fetchStatusHistory,
  fetchAlarmHistory,
  fetchPreviousLotEndTime,
  markLotDispatched,
} from '../db/queries.js';
import { anonymizeBatch, hmacSha256 } from '../anonymizer/anonymizer.js';
import { pushBatch } from '../push/aiClient.js';
import { writeDeadLetter } from '../push/deadLetter.js';
import { RawLotRecord } from '../types/index.js';
import { logger } from '../utils/logger.js';

/**
 * Process unsent LOTs in a 6-step pipeline
 */
export async function processUnsentLots(): Promise<void> {
  // 1. Fetch pending lots (filtered by local file sent_lots.jsonl)
  const pendingLots = await fetchPendingLots();
  
  if (pendingLots.length === 0) {
    return;
  }

  logger.info({ count: pendingLots.length }, 'Found pending lots to process');

  for (const lot of pendingLots) {
    const lotHash = hmacSha256(lot.lotId);
    const equipmentHash = hmacSha256(lot.equipmentId);

    try {
      // 2. Fetch all inspection records with cursor pagination
      const allRecords: RawLotRecord[] = [];
      for await (const page of fetchLotRecordsCursor(lot.lotId)) {
        allRecords.push(...page);
      }

      // 3. Fetch lot summary
      const summary = await fetchLotSummary(lot.lotId);
      if (!summary) {
        logger.warn({ lotHash }, 'Lot summary not found, skipping pipeline');
        continue;
      }

      // 4. Fetch additional context (oracle 2차 검증, 상태/알람 이력)
      // 상태/알람 이력은 "직전 LOT 종료 시각 ~ 이번 LOT 종료 시각" 구간으로 수집한다.
      // 이렇게 해야 LOT 사이의 IDLE/STOP 구간이 batch에 포함되어 가동률/비가동시간이
      // RUN 구간만으로 100%가 되는 문제를 막을 수 있다.
      // 직전 LOT이 없는 첫 LOT은 기존 동작(첫 검사 레코드 시각)을 유지한다.
      const prevLotEndTime = await fetchPreviousLotEndTime(lot.equipmentId, summary.time);
      // 직전 LOT 종료 시각과의 경계 중복(같은 status/alarm 레코드가 두 batch에 잡히는 것)을
      // 피하기 위해 +1ms 해서 윈도우 시작을 배타적으로 만든다.
      const historyStartTime = prevLotEndTime
        ? new Date(prevLotEndTime.getTime() + 1).toISOString()
        : (allRecords.length > 0 ? allRecords[0].time : summary.time).toISOString();
      const lotEndTime = summary.time.toISOString();
      const [oracleAnalysis, statusHistory, alarmHistory] = await Promise.all([
        fetchOracleAnalysis(lot.lotId),
        fetchStatusHistory(lot.equipmentId, historyStartTime, lotEndTime),
        fetchAlarmHistory(lot.equipmentId, historyStartTime, lotEndTime),
      ]);

      // 5. Anonymize batch (HMAC hashes, remove operator_id, sequence mapping)
      const batch = anonymizeBatch(
        lot.lotId,
        lot.equipmentId,
        allRecords,
        summary,
        oracleAnalysis,
        statusHistory,
        alarmHistory
      );

      // 6. Push batch to AI server with retry logic
      const result = await pushBatch(batch);

      // 7. Record result (mark as dispatched locally or write to dead letter)
      if (result.success) {
        await markLotDispatched(lot.lotId);
        logger.info({ batchId: batch.batchId, lotHash, equipmentHash }, 'Batch dispatched successfully');
      } else {
        await writeDeadLetter(batch, result.error ?? 'Unknown push error');
      }

    } catch (err: unknown) {
      const message = err instanceof Error ? err.message : String(err);
      logger.error({ lotHash, message }, 'Pipeline error processing LOT');
    }
  }
}

/**
 * Start node-cron scheduler (runs every minute)
 */
export function startScheduler(): void {
  cron.schedule('* * * * *', () => {
    processUnsentLots().catch((err: unknown) => {
      const message = err instanceof Error ? err.message : String(err);
      logger.error({ message }, 'Scheduler encountered an error');
    });
  });
  logger.info('LOT Batch Scheduler started (1-min interval)');
}
