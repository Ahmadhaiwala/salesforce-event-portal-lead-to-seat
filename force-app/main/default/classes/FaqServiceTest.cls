/**
 * Tests for the portal FAQ: only published, public articles come back, with their category, and a search ranks them.
 */
@IsTest
private class FaqServiceTest {

    private static Id make(String title, String url, String summary, String answer, String category, Boolean isPublic, Boolean publish) {
        Knowledge__kav k = new Knowledge__kav(
            Title = title, UrlName = url, Summary = summary, Answer__c = answer, Language = 'en_US', IsVisibleInPkb = isPublic
        );
        insert k;
        insert new Knowledge__DataCategorySelection(ParentId = k.Id, DataCategoryGroupName = 'Support_Topics', DataCategoryName = category);
        if (publish) {
            Id articleId = [SELECT KnowledgeArticleId FROM Knowledge__kav WHERE Id = :k.Id].KnowledgeArticleId;
            KbManagement.PublishingService.publishArticle(articleId, true);
        }
        return k.Id;
    }

    @TestSetup
    static void setup() {
        make('Paid but ticket unpaid', 'faq-test-paid', 'The bank can take a minute.', '<p>Wait two minutes then refresh.</p>', 'Payments_and_refunds', true, true);
        make('Find my QR code', 'faq-test-qr', 'Where the code is.', '<p>Open <b>My tickets</b> and tap the booking.</p>', 'Booking_and_tickets', true, true);
        make('Staff only article', 'faq-test-staff', 'Internal.', '<p>Not for visitors.</p>', 'Booking_and_tickets', false, true);
        make('Not published yet', 'faq-test-draft', 'Draft.', '<p>Still a draft.</p>', 'Booking_and_tickets', true, false);
    }

    @IsTest
    static void aBlankSearchListsOnlyPublishedPublicArticlesWithTheirCategory() {
        List<FaqService.Article> found = FaqService.search('  ');
        Assert.areEqual(2, found.size(), 'the staff-only article and the draft are left out');
        Assert.areEqual('Find my QR code', found[0].title, 'by title');
        Assert.areEqual('Booking and tickets', found[0].category);
        Assert.areEqual('Payments and refunds', found[1].category);
        Assert.isTrue(found[1].answer.contains('Wait two minutes'));
        Assert.isNotNull(found[0].id);
    }

    @IsTest
    static void wordsRankTheBestMatchFirstAndDropNonMatches() {
        List<FaqService.Article> found = FaqService.search('I paid but my ticket still says unpaid');
        Assert.isFalse(found.isEmpty());
        Assert.areEqual('Paid but ticket unpaid', found[0].title);

        List<FaqService.Article> qr = FaqService.search('where is my qr code');
        Assert.areEqual('Find my QR code', qr[0].title);

        Assert.isTrue(FaqService.search('zebra giraffe').isEmpty());
    }

    @IsTest
    static void aMatchInTheAnswerTextCountsToo() {
        List<FaqService.Article> found = FaqService.search('refresh');
        Assert.areEqual(1, found.size());
        Assert.areEqual('Paid but ticket unpaid', found[0].title);
    }

    @IsTest
    static void fillerWordsAndShortWordsAreIgnored() {
        Assert.areEqual(new List<String>{ 'paid', 'ticket' }, FaqService.wordsOf('How do I get the paid ticket?'));
        Assert.isTrue(FaqService.wordsOf(null).isEmpty());
        // only filler words: nothing to match, so the page shows the full list instead of nothing
        Assert.isTrue(FaqService.wordsOf('how to do it').isEmpty());
        Assert.areEqual(2, FaqService.search('how to do it').size());
    }
}
