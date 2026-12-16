export type AdminRole = 'SUPER_ADMIN' | 'SUPPORT' | 'FINANCE';
export interface Admin { name: string; email?: string; role: AdminRole }
export interface LoginResult { token: string; admin: Admin }

export interface Dashboard {
  paymentsToCheck: number;
  pendingPayments: number;
  activeLicenses: number;
  businesses: number;
  recent: { business: string; plan: string; issuedAt: string }[];
}

export type PaymentStatus = 'SUBMITTED' | 'APPROVED' | 'REJECTED' | string;
export interface Payment {
  id: string;
  createdAt: string;
  business: { name: string };
  orderReference: string;
  plan: string;
  bankReference: string;
  duplicateReference: boolean;
  transferDate: string;
  amount: number;
  expectedAmount: number;
  currency: string;
  status: PaymentStatus;
  reason?: string | null;
  hasReceipt: boolean;
}

export interface BusinessRow {
  id: string;
  name: string;
  owner?: { name: string; email: string } | null;
  createdAt: string;
  licenseStatus: string;
  plan?: string | null;
  devices: number;
  licenseId?: string | null;
}

export interface LicenceRow { id: string; business: { name: string }; plan: string; status: string; issuedAt: string }

export interface Device { id: string; name: string; lastUser?: string | null; lastSeenAt?: string | null; revokedAt?: string | null }
export interface LicenceEvent { createdAt: string; type: string; actor: string; reason?: string | null }
export interface LicenceDetail {
  id: string;
  orderId: string;
  status: string;
  reason?: string | null;
  business: { id: string; name: string };
  plan: { name: string; maxDevices: number; maxUsers: number; maxBranches: number };
  devices: Device[];
  events: LicenceEvent[];
}
export interface Refund { createdAt: string; amount: number; currency: string; reason: string; reference?: string | null; adminEmail: string }

export interface SupportRequest {
  id: string;
  createdAt: string;
  name?: string | null;
  email: string;
  business?: string | null;
  category: string;
  message: string;
  note?: string | null;
  status: string;
}

export interface Plan { code: string; name: string; amount: number; currency: string; maxDevices: number; maxUsers: number; maxBranches: number; active: boolean }
export interface AuditRow { createdAt: string; adminEmail: string; action: string; target?: string | null; detail?: string | null; ip?: string | null }
export interface BusinessExportRow { business: string; owner: string; email: string; registered: string; licence: string; plan: string }
