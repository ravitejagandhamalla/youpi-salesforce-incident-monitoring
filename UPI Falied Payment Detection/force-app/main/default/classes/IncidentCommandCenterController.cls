public with sharing class IncidentCommandCenterController {
    public class ImpactRow {
        @AuraEnabled public Id id;
        @AuraEnabled public Id accountId;
        @AuraEnabled public String accountName;
        @AuraEnabled public String ownerName;
        @AuraEnabled public String impactLevel;
        @AuraEnabled public String outreachStatus;
        @AuraEnabled public Decimal priorityScore;
        @AuraEnabled public String priorityReason;
        @AuraEnabled public Integer openHighPriorityCases;
    }

    @AuraEnabled(cacheable=true)
    public static Incident__c getIncident(Id incidentId) {
        if (incidentId == null) {
            throw new AuraHandledException('Open an incident record to view its command center.');
        }
        List<Incident__c> incidents = [
            SELECT Id, Name, Affected__c, Severity__c, Status__c, Start_Time__c
            FROM Incident__c WHERE Id = :incidentId WITH USER_MODE LIMIT 1
        ];
        return incidents.isEmpty() ? null : incidents[0];
    }

    @AuraEnabled
    public static Integer generateImpacts(Id incidentId) {
        if (incidentId == null) {
            throw new AuraHandledException('An incident is required.');
        }
        Incident__c incident;
        try {
            incident = [
                SELECT Id, Affected__c, Severity__c
                FROM Incident__c WHERE Id = :incidentId WITH USER_MODE LIMIT 1
            ];
        } catch (QueryException e) {
            throw new AuraHandledException('The incident could not be found or you do not have access to it.');
        }

        List<Customer_Product__c> mappings = [
            SELECT Account__c, Account__r.Name, Account__r.OwnerId
            FROM Customer_Product__c
            WHERE Active__c = true AND Product_Name__c = :incident.Affected__c
                AND Account__c != null
            WITH USER_MODE
        ];
        if (mappings.isEmpty()) return 0;

        Set<Id> accountIds = new Set<Id>();
        for (Customer_Product__c mapping : mappings) accountIds.add(mapping.Account__c);

        Set<String> existingKeys = new Set<String>();
        for (Incident_Impact__c existing : [
            SELECT Unique_Number__c FROM Incident_Impact__c
            WHERE Incident_CC__c = :incidentId AND Account__c IN :accountIds WITH USER_MODE
        ]) existingKeys.add(existing.Unique_Number__c);

        Map<Id, Integer> openHighCases = new Map<Id, Integer>();
        for (AggregateResult row : [
            SELECT AccountId accountId, COUNT(Id) caseCount
            FROM Case
            WHERE AccountId IN :accountIds AND IsClosed = false AND Priority = 'High'
            WITH USER_MODE GROUP BY AccountId
        ]) openHighCases.put((Id)row.get('accountId'), (Integer)row.get('caseCount'));

        Decimal severityWeight = configuredWeight(
            incident.Severity__c,
            defaultSeverityWeight(incident.Severity__c)
        );
        Decimal highCaseBonus = configuredWeight('HighCaseBonus', 25);
        Decimal scoreCap = configuredWeight('ScoreCap', 100);
        Map<Id, Incident_Impact__c> byAccount = new Map<Id, Incident_Impact__c>();
        for (Customer_Product__c mapping : mappings) {
            String key = String.valueOf(incidentId) + ':' + String.valueOf(mapping.Account__c);
            if (existingKeys.contains(key) || byAccount.containsKey(mapping.Account__c)) continue;
            Integer caseCount = openHighCases.containsKey(mapping.Account__c) ? openHighCases.get(mapping.Account__c) : 0;
            Boolean hasOpenHighCase = caseCount > 0;
            byAccount.put(mapping.Account__c, new Incident_Impact__c(
                    Incident_CC__c = incidentId,
                Account__c = mapping.Account__c,
                Impact_Level__c = incident.Severity__c == 'Critical' || incident.Severity__c == 'High' || hasOpenHighCase
                    ? 'High' : 'Medium',
                Outreach_Status__c = 'Needs Update',
                Priority_Score__c = cappedPriorityScore(
                    severityWeight,
                    hasOpenHighCase ? highCaseBonus : 0,
                    scoreCap
                ),
                Priority_Reason__c = hasOpenHighCase
                    ? 'High severity incident with ' + String.valueOf(caseCount) + ' open high-priority case(s).'
                    : 'Prioritized based on incident severity: ' + incident.Severity__c + '.',
                    Unique_Number__c = key
            ));
        }
        if (byAccount.isEmpty()) return 0;

        List<Database.SaveResult> results = Database.insert(byAccount.values(), false, AccessLevel.USER_MODE);
        Integer createdCount = 0;
        for (Database.SaveResult result : results) {
            if (result.isSuccess()) {
                createdCount++;
            } else {
                for (Database.Error error : result.getErrors()) {
                    if (error.getStatusCode() != StatusCode.DUPLICATE_VALUE) {
                        throw new AuraHandledException('Could not create impacted customer records: ' + error.getMessage());
                    }
                }
            }
        }
        return createdCount;
    }

    private static Decimal configuredWeight(String developerName, Decimal fallbackValue) {
        Incident_Priority_Weight__mdt setting = Incident_Priority_Weight__mdt.getInstance(developerName);
        return setting == null || setting.Weight__c == null ? fallbackValue : setting.Weight__c;
    }

    private static Decimal defaultSeverityWeight(String severity) {
        if (severity == 'Critical') return 40;
        if (severity == 'High') return 30;
        if (severity == 'Medium') return 20;
        return 10;
    }

    private static Decimal cappedPriorityScore(Decimal severityWeight, Decimal bonus, Decimal scoreCap) {
        Decimal score = severityWeight + bonus;
        return score > scoreCap ? scoreCap : score;
    }

    @AuraEnabled(cacheable=true)
    public static List<ImpactRow> getImpacts(Id incidentId) {
        if (incidentId == null) return new List<ImpactRow>();
        List<Incident_Impact__c> impacts = [
            SELECT Id, Account__c, Account__r.Name, Account__r.Owner.Name,
                   Impact_Level__c, Outreach_Status__c, Priority_Score__c,
                   Priority_Reason__c
            FROM Incident_Impact__c
            WHERE Incident_CC__c = :incidentId
            WITH USER_MODE
            ORDER BY Priority_Score__c DESC, Account__r.Name ASC
        ];
        Set<Id> accountIds = new Set<Id>();
        for (Incident_Impact__c impact : impacts) accountIds.add(impact.Account__c);
        Map<Id, Integer> caseCounts = new Map<Id, Integer>();
        if (!accountIds.isEmpty()) {
            for (AggregateResult row : [
                SELECT AccountId accountId, COUNT(Id) caseCount
                FROM Case WHERE AccountId IN :accountIds AND IsClosed = false AND Priority = 'High'
                WITH USER_MODE GROUP BY AccountId
            ]) caseCounts.put((Id)row.get('accountId'), (Integer)row.get('caseCount'));
        }

        List<ImpactRow> rows = new List<ImpactRow>();
        for (Incident_Impact__c impact : impacts) {
            ImpactRow row = new ImpactRow();
            row.id = impact.Id;
            row.accountId = impact.Account__c;
            row.accountName = impact.Account__r.Name;
            row.ownerName = impact.Account__r.Owner.Name;
            row.impactLevel = impact.Impact_Level__c;
            row.outreachStatus = impact.Outreach_Status__c;
            row.priorityScore = impact.Priority_Score__c;
            row.priorityReason = impact.Priority_Reason__c;
            row.openHighPriorityCases = caseCounts.containsKey(impact.Account__c) ? caseCounts.get(impact.Account__c) : 0;
            rows.add(row);
        }
        return rows;
    }
}