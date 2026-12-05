trigger PaymentEventIncidentTrigger on Payment_Event__c (after insert, after update) {
    PaymentFailureIncidentHandler.evaluate(Trigger.new, Trigger.isUpdate ? Trigger.oldMap : null);
}