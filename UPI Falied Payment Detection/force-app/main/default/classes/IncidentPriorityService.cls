public with sharing class IncidentPriorityService {
    public static Integer recalculateForIncident(Id incidentId) {
        if (incidentId == null) {
            throw new AuraHandledException('Select an incident first.');
        }

        List<Incident__c> incidents = [
            SELECT Id, Severity__c
            FROM Incident__c
            WHERE Id = :incidentId
            WITH USER_MODE
            LIMIT 1
        ];

        if (incidents.isEmpty()) {
            throw new AuraHandledException(
                'Incident not found or you do not have access to it.'
            );
        }

        Incident__c incident = incidents[0];

        List<Incident_Impact__c> impacts = [
            SELECT Id, Account__c
            FROM Incident_Impact__c
            WHERE Incident_CC__c = :incidentId
            WITH USER_MODE
        ];

        if (impacts.isEmpty()) {
            return 0;
        }

        Set<Id> accountIds = new Set<Id>();
        for (Incident_Impact__c impact : impacts) {
            if (impact.Account__c != null) {
                accountIds.add(impact.Account__c);
            }
        }

        Map<Id, Integer> highCaseCounts = new Map<Id, Integer>();

        if (!accountIds.isEmpty()) {
            for (AggregateResult result : [
                SELECT AccountId accountId, COUNT(Id) caseCount
                FROM Case
                WHERE AccountId IN :accountIds
                    AND IsClosed = false
                    AND Priority = 'High'
                WITH USER_MODE
                GROUP BY AccountId
            ]) {
                highCaseCounts.put(
                    (Id) result.get('accountId'),
                    (Integer) result.get('caseCount')
                );
            }
        }

        Integer severityScore = 10;
        if (incident.Severity__c == 'Medium') {
            severityScore = 20;
        } else if (incident.Severity__c == 'High') {
            severityScore = 30;
        } else if (incident.Severity__c == 'Critical') {
            severityScore = 40;
        }

        for (Incident_Impact__c impact : impacts) {
            Integer caseCount = highCaseCounts.containsKey(impact.Account__c)
                ? highCaseCounts.get(impact.Account__c)
                : 0;

            Integer caseBonus = caseCount > 0 ? 25 : 0;
            impact.Priority_Score__c = severityScore + caseBonus;

            if (incident.Severity__c == 'Critical' ||
                incident.Severity__c == 'High' ||
                caseCount > 0) {
                impact.Impact_Level__c = 'High';
            } else if (incident.Severity__c == 'Medium') {
                impact.Impact_Level__c = 'Medium';
            } else {
                impact.Impact_Level__c = 'Low';
            }

            impact.Priority_Reason__c =
                'Incident severity ' + incident.Severity__c +
                ' (' + severityScore + ' points)' +
                (caseCount > 0
                    ? ' plus ' + caseCount +
                      ' open high-priority case(s) (+25 points).'
                    : '.');
        }

        List<Database.SaveResult> results =
            Database.update(impacts, false, AccessLevel.USER_MODE);

        Integer updatedCount = 0;
        List<String> errors = new List<String>();

        for (Database.SaveResult result : results) {
            if (result.isSuccess()) {
                updatedCount++;
            } else {
                for (Database.Error error : result.getErrors()) {
                    errors.add(error.getMessage());
                }
            }
        }

        if (!errors.isEmpty()) {
            throw new AuraHandledException(String.join(errors, '; '));
        }

        return updatedCount;
    }
}