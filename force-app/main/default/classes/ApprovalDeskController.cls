// The Approval Desk page for approvers: what is waiting for me, how long it has waited, what was decided lately, and
// buttons to approve or reject. Special requests (an Opportunity in the Event Request Approval process) only.
//
//   getDesk   one call that fills the page: the counts, the requests waiting for the signed-in user, and the decisions of
//             the last 30 days.
//   decide    approves or rejects one waiting request, as the signed-in user, through the normal approval process. The
//             Opportunity VIP Outcome flow then does what it always does (takes the seats, asks for payment or issues the
//             ticket, sends the emails).
//
// "without sharing" so the page can show the booking details to an approver who only has read access; the approval
// itself is still checked by Salesforce: only the person the request is assigned to can decide it.
public without sharing class ApprovalDeskController {

    @TestVisible private static final Integer LONG_WAIT_DAYS = 2;
    @TestVisible private static final Integer HISTORY_DAYS = 30;
    private static final Integer HISTORY_LIMIT = 50;

    public class Waiting {
        @AuraEnabled public Id workitemId;
        @AuraEnabled public Id bookingId;
        @AuraEnabled public String name;
        @AuraEnabled public String registrationRef;
        @AuraEnabled public String attendee;
        @AuraEnabled public String email;
        @AuraEnabled public String eventName;
        @AuraEnabled public Datetime eventStart;
        @AuraEnabled public Decimal seats;
        @AuraEnabled public Decimal seatsLeft;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Datetime requestedAt;
        @AuraEnabled public Integer daysWaiting;
        @AuraEnabled public Boolean longWait;
    }

    public class Decided {
        @AuraEnabled public Id bookingId;
        @AuraEnabled public String name;
        @AuraEnabled public String registrationRef;
        @AuraEnabled public String attendee;
        @AuraEnabled public String eventName;
        @AuraEnabled public Boolean approved;
        @AuraEnabled public String decidedBy;
        @AuraEnabled public Datetime decidedAt;
        @AuraEnabled public String comments;
        @AuraEnabled public String stage;
        @AuraEnabled public String paymentStatus;
    }

    public class Desk {
        @AuraEnabled public Integer waitingCount;
        @AuraEnabled public Integer longWaitCount;
        @AuraEnabled public Integer approvedCount;
        @AuraEnabled public Integer rejectedCount;
        @AuraEnabled public Integer historyDays;
        @AuraEnabled public List<Waiting> waiting = new List<Waiting>();
        @AuraEnabled public List<Decided> decided = new List<Decided>();
    }

    @AuraEnabled
    public static Desk getDesk() {
        Desk desk = new Desk();
        desk.historyDays = HISTORY_DAYS;
        loadWaiting(desk);
        loadDecided(desk);
        return desk;
    }

    private static void loadWaiting(Desk desk) {
        List<ProcessInstanceWorkitem> items = [
            SELECT Id, CreatedDate, ProcessInstance.TargetObjectId
            FROM ProcessInstanceWorkitem
            WHERE ActorId = :UserInfo.getUserId() AND ProcessInstance.Status = 'Pending'
              AND ProcessInstance.TargetObject.Type = 'Opportunity'
            ORDER BY CreatedDate ASC
        ];
        Set<Id> ids = new Set<Id>();
        for (ProcessInstanceWorkitem w : items) {
            ids.add(w.ProcessInstance.TargetObjectId);
        }
        Map<Id, Opportunity> bookings = bookingsById(ids);
        for (ProcessInstanceWorkitem w : items) {
            Opportunity o = bookings.get(w.ProcessInstance.TargetObjectId);
            if (o == null) {
                continue;
            }
            Waiting r = new Waiting();
            r.workitemId = w.Id;
            r.bookingId = o.Id;
            r.name = o.Name;
            r.registrationRef = o.Registration_Ref__c;
            r.attendee = o.Attendee__r.Name;
            r.email = o.Attendee__r.Email;
            r.eventName = o.Event__r.Name;
            r.eventStart = o.Event__r.Start_Date__c;
            r.seats = o.Seat_Count__c;
            r.seatsLeft = o.Event__r.Remaining_Seats__c;
            r.amount = o.Amount;
            r.requestedAt = w.CreatedDate;
            r.daysWaiting = w.CreatedDate.date().daysBetween(Date.today());
            r.longWait = r.daysWaiting >= LONG_WAIT_DAYS;
            desk.waiting.add(r);
            if (r.longWait) {
                desk.longWaitCount = (desk.longWaitCount == null ? 0 : desk.longWaitCount) + 1;
            }
        }
        desk.waitingCount = desk.waiting.size();
        desk.longWaitCount = desk.longWaitCount == null ? 0 : desk.longWaitCount;
    }

    private static void loadDecided(Desk desk) {
        Datetime since = Datetime.now().addDays(-HISTORY_DAYS);
        // an approver sees the history of their own event's requests, not everybody's; administrators see all
        Id me = UserInfo.getUserId();
        Boolean all = [SELECT PermissionsModifyAllData FROM Profile WHERE Id = :UserInfo.getProfileId()].PermissionsModifyAllData;
        Set<Id> mine = new Map<Id, Opportunity>([SELECT Id FROM Opportunity WHERE Approver__c = :me]).keySet();
        List<ProcessInstance> instances = [
            SELECT Id, Status, TargetObjectId, CompletedDate, LastActorId, LastActor.Name,
                   (SELECT Comments FROM Steps ORDER BY CreatedDate DESC LIMIT 1)
            FROM ProcessInstance
            WHERE Status IN ('Approved', 'Rejected') AND TargetObject.Type = 'Opportunity' AND CompletedDate >= :since
            ORDER BY CompletedDate DESC
            LIMIT 500
        ];
        List<ProcessInstance> visible = new List<ProcessInstance>();
        for (ProcessInstance p : instances) {
            if (visible.size() < HISTORY_LIMIT && (all || mine.contains(p.TargetObjectId) || p.LastActorId == me)) {
                visible.add(p);
            }
        }
        instances = visible;
        Set<Id> ids = new Set<Id>();
        for (ProcessInstance p : instances) {
            ids.add(p.TargetObjectId);
        }
        Map<Id, Opportunity> bookings = bookingsById(ids);
        Integer approved = 0;
        Integer rejected = 0;
        for (ProcessInstance p : instances) {
            Opportunity o = bookings.get(p.TargetObjectId);
            if (o == null) {
                continue;
            }
            Decided d = new Decided();
            d.bookingId = o.Id;
            d.name = o.Name;
            d.registrationRef = o.Registration_Ref__c;
            d.attendee = o.Attendee__r.Name;
            d.eventName = o.Event__r.Name;
            d.approved = p.Status == 'Approved';
            d.decidedBy = p.LastActor == null ? null : p.LastActor.Name;
            d.decidedAt = p.CompletedDate;
            d.comments = p.Steps.isEmpty() ? null : p.Steps[0].Comments;
            d.stage = o.StageName;
            d.paymentStatus = o.Payment_Status__c;
            desk.decided.add(d);
            if (d.approved) {
                approved++;
            } else {
                rejected++;
            }
        }
        desk.approvedCount = approved;
        desk.rejectedCount = rejected;
    }

    private static Map<Id, Opportunity> bookingsById(Set<Id> ids) {
        return new Map<Id, Opportunity>([
            SELECT Id, Name, Registration_Ref__c, Seat_Count__c, Amount, StageName, Payment_Status__c,
                   Attendee__r.Name, Attendee__r.Email,
                   Event__r.Name, Event__r.Start_Date__c, Event__r.Remaining_Seats__c
            FROM Opportunity WHERE Id IN :ids
        ]);
    }

    // AuraHandledException shows "Script-thrown exception" unless its message is set explicitly.
    private static AuraHandledException problem(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }

    // Approves or rejects one waiting request. Returns a short sentence for the page to show.
    @AuraEnabled
    public static String decide(Id workitemId, Boolean approve, String comments) {
        if (workitemId == null || approve == null) {
            throw problem('Nothing to decide.');
        }
        List<ProcessInstanceWorkitem> mine = [
            SELECT Id, ProcessInstance.TargetObjectId FROM ProcessInstanceWorkitem
            WHERE Id = :workitemId AND ActorId = :UserInfo.getUserId() AND ProcessInstance.Status = 'Pending'
        ];
        if (mine.isEmpty()) {
            throw problem('This request is no longer waiting for you. Someone else may have decided it already.');
        }
        Id bookingId = mine[0].ProcessInstance.TargetObjectId;
        try {
            Approval.ProcessWorkitemRequest req = new Approval.ProcessWorkitemRequest();
            req.setWorkitemId(workitemId);
            req.setAction(approve ? 'Approve' : 'Reject');
            req.setComments(String.isBlank(comments) ? null : comments.left(1000));
            Approval.ProcessResult res = Approval.process(req);
            if (!res.isSuccess()) {
                throw problem('The decision could not be saved.');
            }
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw problem('The decision could not be saved: ' + e.getMessage());
        }
        if (!approve) {
            return 'Request rejected.';
        }
        Opportunity o = [SELECT Amount, StageName FROM Opportunity WHERE Id = :bookingId];
        if (o.StageName == 'Quote Sent') {
            return 'Request approved. The attendee is being emailed a payment link; the seats are confirmed once they pay.';
        }
        return 'Request approved. The seats are confirmed.';
    }
}
