import { screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { App } from './App';
import { fakeApi, renderApp } from './test/helpers';

const admin = { token: 't1', admin: { name: 'Ada', role: 'FINANCE' } };
const dashboard = { paymentsToCheck: 2, pendingPayments: 1, activeLicenses: 5, businesses: 9, recent: [{ business: 'Corner Shop', plan: 'Basic', issuedAt: '2026-12-01T10:00:00Z' }] };

beforeEach(() => sessionStorage.clear());

describe('sign in', () => {
  it('signs in and shows the dashboard, with only the pages the role may see', async () => {
    fakeApi({ '/login': admin, '/dashboard': dashboard });
    renderApp(<App />);
    const user = userEvent.setup();
    await user.type(screen.getByLabelText('Email'), 'ada@example.test');
    await user.type(screen.getByLabelText('Password'), 'secret-password');
    await user.type(screen.getByLabelText(/six-digit code/i), '123456');
    await user.click(screen.getByRole('button', { name: 'Sign in' }));
    expect(await screen.findByText('Corner Shop')).toBeInTheDocument();
    expect(screen.getByText('9')).toBeInTheDocument();
    const nav = screen.getByRole('navigation', { name: 'Main' });
    expect(nav).toHaveTextContent('Payments');
    expect(nav).not.toHaveTextContent('Support');
  });

  it('shows the server message when sign-in fails and clears the secrets', async () => {
    fakeApi({ '/login': { message: 'Wrong email, password or code' } }, 401);
    renderApp(<App />);
    const user = userEvent.setup();
    await user.type(screen.getByLabelText('Email'), 'ada@example.test');
    await user.type(screen.getByLabelText('Password'), 'nope');
    await user.type(screen.getByLabelText(/six-digit code/i), '000000');
    await user.click(screen.getByRole('button', { name: 'Sign in' }));
    expect(await screen.findByText('Wrong email, password or code')).toBeInTheDocument();
    expect(screen.getByLabelText('Password')).toHaveValue('');
  });
});

describe('payments', () => {
  const payment = { id: 'p1', createdAt: '2026-12-01T10:00:00Z', business: { name: 'Corner Shop' }, orderReference: 'ORD-1', plan: 'Basic', bankReference: 'BR-77', duplicateReference: true, transferDate: '2026-12-01', amount: 5000, expectedAmount: 5000, currency: 'LKR', status: 'SUBMITTED', hasReceipt: false };

  it('will not approve until the bank check is ticked, then approves', async () => {
    sessionStorage.setItem('sp-admin-session', JSON.stringify(admin));
    const calls = fakeApi({ '/payments': [payment], '/payments/p1/approve': {} });
    renderApp(<App />, '/payments');
    const user = userEvent.setup();
    expect(await screen.findByText('BR-77')).toBeInTheDocument();
    expect(screen.getByText('Used before')).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: 'Approve' }));
    await user.click(screen.getByRole('button', { name: 'Approve and issue licence' }));
    expect(await screen.findByText('Tick the box to confirm.')).toBeInTheDocument();
    expect(calls.some((c) => c.url.endsWith('/approve'))).toBe(false);
    await user.click(screen.getByRole('checkbox'));
    await user.click(screen.getByRole('button', { name: 'Approve and issue licence' }));
    await waitFor(() => expect(calls.some((c) => c.url === '/payments/p1/approve' && c.init?.method === 'POST')).toBe(true));
  });

  it('needs a written reason to reject', async () => {
    sessionStorage.setItem('sp-admin-session', JSON.stringify(admin));
    const calls = fakeApi({ '/payments': [payment], '/payments/p1/reject': {} });
    renderApp(<App />, '/payments');
    const user = userEvent.setup();
    await user.click(await screen.findByRole('button', { name: 'Reject' }));
    await user.click(screen.getAllByRole('button', { name: 'Reject' }).at(-1)!);
    expect(await screen.findByText('Write a reason.')).toBeInTheDocument();
    await user.type(screen.getByLabelText(/reason/i), 'Amount does not match');
    await user.click(screen.getAllByRole('button', { name: 'Reject' }).at(-1)!);
    await waitFor(() => {
      const c = calls.find((x) => x.url === '/payments/p1/reject');
      expect(JSON.parse(String(c?.init?.body))).toEqual({ reason: 'Amount does not match' });
    });
  });
});

describe('licence actions', () => {
  it('only a super admin sees suspend and revoke', async () => {
    const licence = { id: 'l1', orderId: 'o1', status: 'ACTIVE', business: { id: 'b1', name: 'Corner Shop' }, plan: { name: 'Basic', maxDevices: 2, maxUsers: 5, maxBranches: 1 }, devices: [], events: [] };
    sessionStorage.setItem('sp-admin-session', JSON.stringify(admin));
    fakeApi({ '/licenses/l1': licence, '/licenses/l1/refunds': [] });
    const { unmount } = renderApp(<App />, '/licences/l1');
    expect(await screen.findByRole('heading', { name: 'Corner Shop' })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Suspend' })).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Record a refund' })).toBeInTheDocument();
    unmount();
    sessionStorage.setItem('sp-admin-session', JSON.stringify({ token: 't', admin: { name: 'Boss', role: 'SUPER_ADMIN' } }));
    renderApp(<App />, '/licences/l1');
    expect(await screen.findByRole('button', { name: 'Suspend' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Revoke' })).toBeInTheDocument();
  });
});

describe("a shop's data export", () => {
  const rows = [{ id: 'b1', name: 'Corner Shop', createdAt: '2026-12-01T10:00:00Z', licenseStatus: 'ACTIVE', devices: 1 }];

  it('asks for a reason and a confirmation before anything is downloaded', async () => {
    sessionStorage.setItem('sp-admin-session', JSON.stringify({ token: 't1', admin: { name: 'Ada', role: 'SUPER_ADMIN' } }));
    const calls = fakeApi({ '/businesses': rows, '/businesses/b1/export': {} });
    URL.createObjectURL = vi.fn(() => 'blob:test');
    const click = vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(() => {});
    renderApp(<App />, '/businesses');
    const user = userEvent.setup();
    await user.click(await screen.findByRole('button', { name: 'Export data' }));
    await user.click(screen.getByRole('button', { name: 'Download' }));
    expect(await screen.findByText('Write a reason.')).toBeInTheDocument();
    await user.type(screen.getByLabelText(/reason/i), 'Owner asked by email');
    await user.click(screen.getByRole('button', { name: 'Download' }));
    expect(await screen.findByText('Tick the box to confirm.')).toBeInTheDocument();
    expect(calls.some((c) => c.url.endsWith('/export'))).toBe(false);
    await user.click(screen.getByRole('checkbox'));
    await user.click(screen.getByRole('button', { name: 'Download' }));
    await waitFor(() => expect(click).toHaveBeenCalled());
    const c = calls.find((x) => x.url === '/businesses/b1/export');
    expect(JSON.parse(String(c?.init?.body))).toEqual({ reason: 'Owner asked by email' });
    click.mockRestore();
  });

  it('is not offered to other roles', async () => {
    sessionStorage.setItem('sp-admin-session', JSON.stringify(admin));
    fakeApi({ '/businesses': rows });
    renderApp(<App />, '/businesses');
    expect(await screen.findByText('Corner Shop')).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Export data' })).not.toBeInTheDocument();
  });
});
