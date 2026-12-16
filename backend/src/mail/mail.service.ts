import { Injectable, Logger } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import * as nodemailer from 'nodemailer';

@Injectable()
export class MailService {
  private readonly logger = new Logger(MailService.name);
  private transporter: nodemailer.Transporter | null = null;
  private fromAddress: string;

  constructor(private config: ConfigService) {
    const host = this.config.get<string>('SMTP_HOST');
    const port = this.config.get<string>('SMTP_PORT');
    const user = this.config.get<string>('SMTP_USER');
    const pass = this.config.get<string>('SMTP_PASS');
    this.fromAddress = this.config.get<string>('SMTP_FROM') || user || 'no-reply@shoppilot.local';

    if (!host || !port || !user || !pass) {
      this.logger.warn('SMTP not configured (SMTP_HOST/PORT/USER/PASS) - invite emails will not be sent. See .env.example.');
      return;
    }

    this.transporter = nodemailer.createTransport({
      host,
      port: Number(port),
      secure: Number(port) === 465,
      auth: { user, pass },
    });
  }

  get isConfigured(): boolean {
    return this.transporter !== null;
  }

  async send(to: string, subject: string, text: string): Promise<boolean> {
    if (!this.transporter) return false;
    try {
      await this.transporter.sendMail({ from: this.fromAddress, to, subject, text });
      return true;
    } catch (err) {
      this.logger.error(`Failed to send "${subject}": ${err}`);
      return false;
    }
  }

  async sendStaffInvite(params: {
    to: string;
    staffName: string;
    businessName: string;
    inviterName: string;
    tempPassword: string;
    role: string;
  }): Promise<boolean> {
    if (!this.transporter) return false;

    const subject = `You've been invited to join ${params.businessName} on ShopPilot`;
    const text = [
      `Hi ${params.staffName},`,
      ``,
      `${params.inviterName} has added you as a ${params.role} on ${params.businessName}'s ShopPilot account.`,
      ``,
      `Email: ${params.to}`,
      `Temporary password: ${params.tempPassword}`,
      ``,
      `Log in with these details in the ShopPilot app. You can change your password after logging in.`,
    ].join('\n');

    try {
      await this.transporter.sendMail({ from: this.fromAddress, to: params.to, subject, text });
      return true;
    } catch (err) {
      this.logger.error(`Failed to send invite email to ${params.to}: ${err}`);
      return false;
    }
  }
}
