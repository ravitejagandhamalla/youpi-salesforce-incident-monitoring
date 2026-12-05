public without sharing class PaymentFailureIncidentHandler {
    private static final Integer FAILURE_THRESHOLD = 3;
    private static final Integer WINDOW_MINUTES = 5;
    private static final String AFFECTED_PRODUCT = 'YOUPI Payment Gateway demo1';

    public static void evaluate(List<Payment_Event__c> newEvents, Map<Id, Payment_Event__c> oldMap) {
        List<Payment_Event__c> candidates = new List<Payment_Event__c>();
        Datetime earliestWindowStart;
        Datetime latestEventTime;

        for (Payment_Event__c eventRecord : newEvents) {
            if (!isFailure(eventRecord.Event_Type__c)) continue;
            Payment_Event__c oldRecord = oldMap == null ? null : oldMap.get(eventRecord.Id);
            if (oldRecord != null && isFailure(oldRecord.Event_Type__c)) continue;

            Datetime eventTime = eventRecord.Webhook_Received_At__c == null
                ? System.now() : eventRecord.Webhook_Received_At__c;
            candidates.add(eventRecord);
            Datetime windowStart = eventTime.addMinutes(-WINDOW_MINUTES);
            if (earliestWindowStart == null || windowStart < earliestWindowStart) earliestWindowStart = windowStart;
            if (latestEventTime == null || eventTime > latestEventTime) latestEventTime = eventTime;
        }
        if (candidates.isEmpty()) return;

        List<Payment_Event__c> recentFailures = [
            SELECT Id, YOUPI_Payment_Id__c, YOUPI_Delivery_Id__c, Webhook_Received_At__c
            FROM Payment_Event__c
            WHERE Event_Type__c IN ('FAILED', 'EXPIRED', 'CANCELLED')
                AND Webhook_Received_At__c >= :earliestWindowStart
                AND Webhook_Received_At__c <= :latestEventTime
        ];

        Boolean thresholdReached = false;
        for (Payment_Event__c candidate : candidates) {
            Datetime eventTime = candidate.Webhook_Received_At__c == null
                ? System.now() : candidate.Webhook_Received_At__c;
            Datetime windowStart = eventTime.addMinutes(-WINDOW_MINUTES);
            Set<String> uniquePayments = new Set<String>();
            for (Payment_Event__c failure : recentFailures) {
                Datetime failureTime = failure.Webhook_Received_At__c;
                if (failureTime == null || failureTime < windowStart || failureTime > eventTime) continue;
                String key = String.isBlank(failure.YOUPI_Payment_Id__c)
                    ? (String.isBlank(failure.YOUPI_Delivery_Id__c)
                        ? String.valueOf(failure.Id) : failure.YOUPI_Delivery_Id__c)
                    : failure.YOUPI_Payment_Id__c;
                uniquePayments.add(key);
            }
            // The bridge normally supplies a receive timestamp. Include a newly
            // inserted candidate if an older/manual integration omitted it.
            if (candidate.Webhook_Received_At__c == null) {
                uniquePayments.add(String.isBlank(candidate.YOUPI_Payment_Id__c)
                    ? (String.isBlank(candidate.YOUPI_Delivery_Id__c)
                        ? String.valueOf(candidate.Id) : candidate.YOUPI_Delivery_Id__c)
                    : candidate.YOUPI_Payment_Id__c);
            }
            if (uniquePayments.size() >= FAILURE_THRESHOLD) {
                thresholdReached = true;
                break;
            }
        }
        if (!thresholdReached) return;

        List<Incident__c> activeIncidents = [
            SELECT Id FROM Incident__c
            WHERE Affected__c = :AFFECTED_PRODUCT AND Status__c != 'Resolved'
            LIMIT 1 FOR UPDATE
        ];
        if (!activeIncidents.isEmpty()) return;

        Datetime incidentCreatedAt = System.now();
        insert new Incident__c(
            Affected__c = AFFECTED_PRODUCT,
            Severity__c = 'High',
            Status__c = 'Investigating',
            Start_Time__c = Time.newInstance(
                incidentCreatedAt.hour(),
                incidentCreatedAt.minute(),
                incidentCreatedAt.second(),
                0
            )
        );
    }

    private static Boolean isFailure(String eventType) {
        return eventType == 'FAILED' || eventType == 'EXPIRED' || eventType == 'CANCELLED';
    }
}