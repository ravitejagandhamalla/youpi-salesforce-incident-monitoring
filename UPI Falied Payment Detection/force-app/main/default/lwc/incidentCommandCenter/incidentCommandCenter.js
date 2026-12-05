import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getIncident from '@salesforce/apex/IncidentCommandCenterController.getIncident';
import getImpacts from '@salesforce/apex/IncidentCommandCenterController.getImpacts';
import generateImpacts from '@salesforce/apex/IncidentCommandCenterController.generateImpacts';

const COLUMNS = [
    { label: 'Customer', fieldName: 'accountName', type: 'text' },
    { label: 'Account Owner', fieldName: 'ownerName', type: 'text' },
    { label: 'Impact', fieldName: 'impactLevel', type: 'text' },
    { label: 'Priority', fieldName: 'priorityScore', type: 'number', initialWidth: 100 },
    { label: 'Open High Cases', fieldName: 'openHighPriorityCases', type: 'number', initialWidth: 145 },
    { label: 'Outreach', fieldName: 'outreachStatus', type: 'text' },
    { label: 'Why this is prioritized', fieldName: 'priorityReason', type: 'text', wrapText: true }
];

export default class IncidentCommandCenter extends LightningElement {
    @api recordId;
    columns = COLUMNS;
    incident;
    impacts = [];
    isBusy = false;
    errorMessage;
    wiredImpactsResult;

    @wire(getIncident, { incidentId: '$recordId' })
    wiredIncident({ data, error }) {
        if (data) {
            this.incident = data;
            this.errorMessage = undefined;
        } else if (error) {
            this.errorMessage = this.reduceError(error);
        }
    }

    @wire(getImpacts, { incidentId: '$recordId' })
    wiredImpactList(result) {
        this.wiredImpactsResult = result;
        if (result.data) {
            this.impacts = result.data;
            this.errorMessage = undefined;
        } else if (result.error) {
            this.errorMessage = this.reduceError(result.error);
        }
    }

    get impactCount() { return this.impacts.length; }
    get needsUpdateCount() { return this.impacts.filter((row) => row.outreachStatus === 'Needs Update').length; }
    get criticalCount() { return this.impacts.reduce((total, row) => total + row.openHighPriorityCases, 0); }
    get hasImpacts() { return this.impacts.length > 0; }

    async handleGenerate() {
        this.isBusy = true;
        try {
            const created = await generateImpacts({ incidentId: this.recordId });
            await refreshApex(this.wiredImpactsResult);
            this.dispatchEvent(new ShowToastEvent({
                title: 'Customer impact list updated',
                message: created ? `${created} impacted account(s) added.` : 'No new accounts found. Existing impacts were kept.',
                variant: 'success'
            }));
        } catch (error) {
            this.errorMessage = this.reduceError(error);
        } finally {
            this.isBusy = false;
        }
    }

    async handleRefresh() {
        this.isBusy = true;
        try {
            await refreshApex(this.wiredImpactsResult);
        } catch (error) {
            this.errorMessage = this.reduceError(error);
        } finally {
            this.isBusy = false;
        }
    }

    reduceError(error) {
        return error?.body?.message || error?.message || 'Something went wrong loading the incident.';
    }
}