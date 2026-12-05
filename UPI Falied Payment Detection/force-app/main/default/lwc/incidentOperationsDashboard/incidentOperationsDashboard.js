import { LightningElement, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import getDashboardData from '@salesforce/apex/IncidentOperationsDashboardController.getDashboardData';

const SEVERITY_COLORS = { Critical: 'critical', High: 'high', Medium: 'medium', Low: 'low' };
const STATUS_COLORS = { Investigating: 'investigating', Identified: 'identified', Monitoring: 'monitoring', Resolved: 'resolved' };
const OUTREACH_COLORS = { 'Needs Update': 'needs-update', 'In Progress': 'in-progress', Contacted: 'contacted', Complete: 'complete', 'Draft - Pending Review': 'needs-update', 'Approved_Ready to Send': 'complete', 'Changes Requested': 'high' };

export default class IncidentOperationsDashboard extends LightningElement {
    data;
    error;
    wiredResult;
    loading = true;
    lastUpdated = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });

    @wire(getDashboardData)
    wiredDashboard(result) {
        this.wiredResult = result;
        if (result.data) {
            this.data = result.data;
            this.error = undefined;
            this.loading = false;
            this.lastUpdated = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
        } else if (result.error) {
            this.error = result.error.body?.message || 'Dashboard data could not be loaded.';
            this.loading = false;
        }
    }

    get severitySlices() { return this.decorate(this.data?.severity, SEVERITY_COLORS); }
    get statusSlices() { return this.decorate(this.data?.incidentStatus, STATUS_COLORS); }
    get outreachSlices() { return this.decorate(this.data?.outreachStatus, OUTREACH_COLORS); }
    get outcomeSlices() { return this.decorate(this.data?.outreachOutcome, OUTREACH_COLORS); }
    get priorityAccounts() {
        return (this.data?.priorityAccounts || []).map((item) => ({
            ...item,
            initials: (item.accountName || 'A').slice(0, 1).toUpperCase(),
            scoreLabel: item.priorityScore == null ? '—' : `${item.priorityScore}/100`,
            style: `--bar-width:${Math.max(0, Math.min(Number(item.priorityScore) || 0, 100))}%;`,
            severityClass: `severity-pill severity-${SEVERITY_COLORS[item.severity] || 'medium'}`
        }));
    }
    get hasPriorityAccounts() { return this.priorityAccounts.length > 0; }
    get hasData() { return (this.data?.incidentCount || 0) > 0 || (this.data?.impactedAccountCount || 0) > 0; }
    get resolvedCount() { return this.data?.incidentStatus?.find((row) => row.label === 'Resolved')?.value || 0; }
    decorate(slices = [], palette = {}) {
        return slices.map((slice) => ({
            ...slice,
            style: `--bar-width:${Math.max(slice.percent, slice.value ? 4 : 0)}%;`,
            colorClass: `bar-fill bar-${palette[slice.label] || 'default'}`
        }));
    }

    async handleRefresh() {
        this.loading = true;
        try {
            await refreshApex(this.wiredResult);
        } catch (error) {
            this.error = error.body?.message || 'Dashboard refresh failed.';
        } finally {
            this.loading = false;
        }
    }
}