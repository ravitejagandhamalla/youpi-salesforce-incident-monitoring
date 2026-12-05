public with sharing class IncidentOperationsDashboardController {
    public class Slice {
        @AuraEnabled public String label;
        @AuraEnabled public Integer value;
        @AuraEnabled public Decimal percent;
        public Slice(String label, Integer value, Decimal percent) {
            this.label = label;
            this.value = value;
            this.percent = percent;
        }
    }

    public class DashboardData {
        @AuraEnabled public Integer incidentCount;
        @AuraEnabled public Integer openIncidentCount;
        @AuraEnabled public Integer impactedAccountCount;
        @AuraEnabled public Integer outreachPendingCount;
        @AuraEnabled public List<Slice> severity;
        @AuraEnabled public List<Slice> incidentStatus;
        @AuraEnabled public List<Slice> outreachStatus;
        @AuraEnabled public List<Slice> outreachOutcome;
        @AuraEnabled public List<ImpactItem> priorityAccounts;
    }

    public class ImpactItem {
        @AuraEnabled public Id id;
        @AuraEnabled public String accountName;
        @AuraEnabled public String incidentName;
        @AuraEnabled public String severity;
        @AuraEnabled public String outreachStatus;
        @AuraEnabled public Decimal priorityScore;
    }

    @AuraEnabled(cacheable=true)
    public static DashboardData getDashboardData() {
        DashboardData data = new DashboardData();
        data.severity = new List<Slice>();
        data.incidentStatus = new List<Slice>();
        data.outreachStatus = new List<Slice>();
        data.outreachOutcome = new List<Slice>();
        data.priorityAccounts = new List<ImpactItem>();

        data.incidentCount = [SELECT COUNT() FROM Incident__c WITH USER_MODE];
        data.openIncidentCount = [
            SELECT COUNT() FROM Incident__c
            WHERE Status__c != 'Resolved' WITH USER_MODE
        ];
        data.impactedAccountCount = [SELECT COUNT() FROM Incident_Impact__c WITH USER_MODE];
        data.outreachPendingCount = [
            SELECT COUNT() FROM Incident_Impact__c
            WHERE Outreach_Status__c = 'Needs Update' WITH USER_MODE
        ];
        data.outreachPendingCount += [
            SELECT COUNT() FROM Customer_Outreach__c
            WHERE Outcome__c = 'Draft - Pending Review' WITH USER_MODE
        ];

        for (AggregateResult row : [
            SELECT Severity__c label, COUNT(Id) amount FROM Incident__c
            WITH USER_MODE GROUP BY Severity__c
        ]) {
            data.severity.add(new Slice((String)row.get('label'), (Integer)row.get('amount'), 0));
        }
        setPercents(data.severity);

        for (AggregateResult row : [
            SELECT Status__c label, COUNT(Id) amount FROM Incident__c
            WITH USER_MODE GROUP BY Status__c
        ]) {
            data.incidentStatus.add(new Slice((String)row.get('label'), (Integer)row.get('amount'), 0));
        }
        setPercents(data.incidentStatus);

        for (AggregateResult row : [
            SELECT Outreach_Status__c label, COUNT(Id) amount FROM Incident_Impact__c
            WITH USER_MODE GROUP BY Outreach_Status__c
        ]) {
            data.outreachStatus.add(new Slice((String)row.get('label'), (Integer)row.get('amount'), 0));
        }
        setPercents(data.outreachStatus);

        for (AggregateResult row : [
            SELECT Outcome__c label, COUNT(Id) amount FROM Customer_Outreach__c
            WITH USER_MODE GROUP BY Outcome__c
        ]) {
            data.outreachOutcome.add(new Slice((String)row.get('label'), (Integer)row.get('amount'), 0));
        }
        setPercents(data.outreachOutcome);

        for (Incident_Impact__c impact : [
            SELECT Id, Account__r.Name, Incident_CC__r.Name, Incident_CC__r.Severity__c,
                   Outreach_Status__c, Priority_Score__c
            FROM Incident_Impact__c WITH USER_MODE
            ORDER BY Priority_Score__c DESC NULLS LAST, LastModifiedDate DESC
            LIMIT 8
        ]) {
            ImpactItem item = new ImpactItem();
            item.id = impact.Id;
            item.accountName = impact.Account__r == null ? 'Unlinked account' : impact.Account__r.Name;
            item.incidentName = impact.Incident_CC__r == null ? 'Unlinked incident' : impact.Incident_CC__r.Name;
            item.severity = impact.Incident_CC__r == null ? '—' : impact.Incident_CC__r.Severity__c;
            item.outreachStatus = impact.Outreach_Status__c;
            item.priorityScore = impact.Priority_Score__c;
            data.priorityAccounts.add(item);
        }
        return data;
    }

    private static void setPercents(List<Slice> slices) {
        Integer total = 0;
        for (Slice item : slices) total += item.value;
        for (Slice item : slices) {
            item.percent = total == 0 ? 0 : (Decimal.valueOf(String.valueOf(item.value)) * 100 / total).setScale(0);
        }
    }
}