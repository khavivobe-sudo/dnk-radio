/**
 * Real-Time Founder Telegram Bot Notifications (`v8.0.0`)
 *
 * Configured exclusively via Railway environment variables (never hardcoded):
 *  - TELEGRAM_BOT_TOKEN : Bot token from @BotFather
 *  - TELEGRAM_CHAT_ID   : Founder private chat or private admin group ID
 *
 * Sends instant formatted alerts for:
 *  - MB Bank automated top-up credits + running bank balance + system circulation
 *  - 30% Diamond Buyback Cashout requests (with exact net VND & bank info)
 *  - Anti-hack Whale / Balance Anomaly warnings
 */
import { logger } from '../lib/logger.ts';

export function escapeTelegramHtml(input: unknown): string {
  return String(input ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

const escHtml = escapeTelegramHtml;

function fmtNum(n: number): string {
  return Math.trunc(Number(n) || 0).toLocaleString('vi-VN');
}

export function getTelegramConfig(): { configured: boolean; botToken: string; chatId: string } {
  const botToken = (process.env.TELEGRAM_BOT_TOKEN ?? '').trim();
  const chatId = (process.env.TELEGRAM_CHAT_ID ?? '').trim();
  // Strict BotFather token validation prevents URL path/query injection into api.telegram.org.
  const validToken = /^\d{5,15}:[A-Za-z0-9_-]{20,80}$/.test(botToken);
  return {
    configured: validToken && chatId.length > 0,
    botToken: validToken ? botToken : '',
    chatId,
  };
}

export async function sendTelegramMessage(htmlText: string): Promise<{ ok: boolean; skipped?: boolean; error?: string }> {
  const cfg = getTelegramConfig();
  if (!cfg.configured) {
    return { ok: false, skipped: true, error: 'TELEGRAM_BOT_TOKEN hoặc TELEGRAM_CHAT_ID chưa được cấu hình' };
  }
  const url = `https://api.telegram.org/bot${cfg.botToken}/sendMessage`;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 6500);
  try {
    const res = await fetch(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        chat_id: cfg.chatId,
        text: htmlText,
        parse_mode: 'HTML',
        disable_web_page_preview: true,
      }),
      signal: controller.signal,
    });
    if (!res.ok) {
      const body = await res.text().catch(() => '');
      logger.warn('telegram_send_failed', { status: res.status, body: body.slice(0, 200) });
      return { ok: false, error: `Telegram HTTP ${res.status}` };
    }
    return { ok: true };
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    logger.warn('telegram_send_error', { error: msg });
    return { ok: false, error: msg };
  } finally {
    clearTimeout(timer);
  }
}

export async function notifyTelegramTopup(params: {
  username: string;
  displayName: string;
  transferCode: string;
  amountVnd: number;
  creditedDiamonds: number;
  newBalance: number;
  vipTier: number;
  bankRefNo: string;
  bankBalanceVnd?: number | null;
  systemDiamondsTotal?: number | null;
}): Promise<void> {
  const lines = [
    `💎 <b>NẠP KIM CƯƠNG MB BANK THÀNH CÔNG</b>`,
    `• Tài khoản: <b>${escHtml(params.displayName)}</b> (<code>@${escHtml(params.username)}</code>)`,
    `• Nội dung CK: <code>${escHtml(params.transferCode)}</code>`,
    `• Tiền thực nhận: <b>+${fmtNum(params.amountVnd)} VNĐ</b>`,
    `• Kim cương cộng: <b>+${fmtNum(params.creditedDiamonds)} 💎</b> (Số dư mới: ${fmtNum(params.newBalance)} 💎 · VIP ${params.vipTier})`,
    `• Mã GD MB Bank: <code>${escHtml(params.bankRefNo)}</code>`,
  ];
  if (params.bankBalanceVnd !== null && params.bankBalanceVnd !== undefined && Number.isFinite(params.bankBalanceVnd)) {
    lines.push(`• Số dư MB Bank hiện tại: <b>${fmtNum(params.bankBalanceVnd)} VNĐ</b>`);
  }
  if (params.systemDiamondsTotal !== null && params.systemDiamondsTotal !== undefined && Number.isFinite(params.systemDiamondsTotal)) {
    lines.push(`• Tổng Kim Cương lưu thông toàn hệ thống: <b>${fmtNum(params.systemDiamondsTotal)} 💎</b>`);
  }
  await sendTelegramMessage(lines.join('\n'));
}

export async function notifyTelegramCashoutRequest(params: {
  requestId: string;
  username: string;
  displayName: string;
  diamondsGross: number;
  feeDiamonds: number;
  netPayoutVnd: number;
  bankName: string;
  bankAccountNumber: string;
  accountHolderName: string;
  userNote?: string;
  remainingBalance: number;
}): Promise<void> {
  const lines = [
    `🏦 <b>YÊU CẦU THU HỒI KIM CƯƠNG / ĐỔI THƯỞNG (CHIẾT KHẤU 30%)</b>`,
    `• Mã lệnh: <code>${escHtml(params.requestId.slice(0, 12))}</code>`,
    `• Thành viên: <b>${escHtml(params.displayName)}</b> (<code>@${escHtml(params.username)}</code>)`,
    `• Đã trừ ngay: <b>-${fmtNum(params.diamondsGross)} 💎</b> (Phí nền tảng 30%: ${fmtNum(params.feeDiamonds)} 💎)`,
    `• Số tiền Admin cần chuyển (70%): <b>${fmtNum(params.netPayoutVnd)} VNĐ</b>`,
    `• Ngân hàng: <b>${escHtml(params.bankName)}</b>`,
    `• Số tài khoản: <code>${escHtml(params.bankAccountNumber)}</code>`,
    `• Chủ tài khoản: <b>${escHtml(params.accountHolderName)}</b>`,
    `• Số dư còn lại của user: ${fmtNum(params.remainingBalance)} 💎`,
  ];
  if (params.userNote && params.userNote.trim()) {
    lines.push(`• Ghi chú: ${escHtml(params.userNote.trim())}`);
  }
  lines.push(`👉 Vào Cổng Quản Trị (/admin-portal/) → Tab Giám Sát Dòng Tiền để đối soát & duyệt.`);
  await sendTelegramMessage(lines.join('\n'));
}

export async function notifyTelegramAnomalyAlert(params: {
  username: string;
  userId: string;
  currentDiamonds: number;
  expectedMaxDiamonds: number;
  reason: string;
}): Promise<void> {
  const lines = [
    `🚨 <b>CẢNH BÁO BẤT THƯỜNG SỐ DƯ KIM CƯƠNG!</b>`,
    `• Thành viên: <code>@${escHtml(params.username)}</code> (<code>${escHtml(params.userId)}</code>)`,
    `• Số dư hiện giữ: <b>${fmtNum(params.currentDiamonds)} 💎</b> (~${fmtNum(params.currentDiamonds * 1000)} VNĐ)`,
    `• Ngưỡng đối soát: ${fmtNum(params.expectedMaxDiamonds)} 💎`,
    `• Nguyên nhân nghi vấn: ${escHtml(params.reason)}`,
    `⚠️ Vui lòng mở ngay Admin Portal → Giám Sát Dòng Tiền để kiểm tra & khóa nếu có dấu hiệu bất thường!`,
  ];
  await sendTelegramMessage(lines.join('\n'));
}
