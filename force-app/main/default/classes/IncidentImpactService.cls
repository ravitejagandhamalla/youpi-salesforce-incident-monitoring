public with sharing class IncidentImpactService {
    public static Integer generateForIncident(Id incidentId) {
        if (incidentId == null) {
            throw new AuraHandledException('Select an incident first.');
        }

        List<Incident__c> incidents = [
            SELECT Id, Affected__c, Severity__c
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

        List<Customer_Product__c> mappings = [
            SELECT Account__c
            FROM Customer_Product__c
            WHERE Active__c = true
                AND Product_Name__c = :incident.Affected__c
                AND Account__c != null
            WITH USER_MODE
        ];

        Set<Id> accountIds = new Set<Id>();
        for (Customer_Product__c mapping : mappings) {
            accountIds.add(mapping.Account__c);
        }

        if (accountIds.isEmpty()) {
            return 0;
        }

        Set<Id> existingAccountIds = new Set<Id>();
        for (Incident_Impact__c impact : [
            SELECT Account__c
            FROM Incident_Impact__c
            WHERE 	Incident_CC__c = :incidentId
                AND Account__c IN :accountIds
            WITH USER_MODE
        ]) {
            existingAccountIds.add(impact.Account__c);
        }

        List<Incident_Impact__c> impactsToInsert =
            new List<Incident_Impact__c>();
        Set<Id> accountsAdded = new Set<Id>();

        for (Customer_Product__c mapping : mappings) {
            Id accountId = mapping.Account__c;

            // Skip existing impacts and duplicate product mappings.
            if (existingAccountIds.contains(accountId) ||
                accountsAdded.contains(accountId)) {
                continue;
            }

            accountsAdded.add(accountId);

            String impactLevel = 'Low';
            if (incident.Severity__c == 'Critical' ||
                incident.Severity__c == 'High') {
                impactLevel = 'High';
            } else if (incident.Severity__c == 'Medium') {
                impactLevel = 'Medium';
            }

            impactsToInsert.add(new Incident_Impact__c(
                Incident_CC__c = incidentId,
                Account__c = accountId,
                Impact_Level__c = impactLevel,
                Outreach_Status__c = 'Needs Update',
                Unique_Number__c =
                    String.valueOf(incidentId) + ':' + String.valueOf(accountId)
            ));
        }

        if (impactsToInsert.isEmpty()) {
            return 0;
        }

        List<Database.SaveResult> results =
            Database.insert(impactsToInsert, false, AccessLevel.USER_MODE);

        Integer createdCount = 0;
        List<String> errors = new List<String>();

        for (Database.SaveResult result : results) {
            if (result.isSuccess()) {
                createdCount++;
            } else {
                for (Database.Error error : result.getErrors()) {
                    // A duplicate key can happen if two runs overlap.
                    if (error.getStatusCode() != StatusCode.DUPLICATE_VALUE) {
                        errors.add(error.getMessage());
                    }
                }
            }
        }

        if (!errors.isEmpty()) {
            throw new AuraHandledException(String.join(errors, '; '));
        }

        return createdCount;
    }
}