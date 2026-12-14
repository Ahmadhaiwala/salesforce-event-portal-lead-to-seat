// Publishes the starter help articles that are still drafts: ticks the Customer and Public Knowledge Base channels
// (the Internal app channel is always on), then publishes each one. Safe to run again: only drafts are touched.
// Nothing is held back now: the Get help button the contact-support article describes is live.
Set<String> hold = new Set<String>();
List<Knowledge__kav> drafts = [
    SELECT Id, KnowledgeArticleId, UrlName FROM Knowledge__kav
    WHERE PublishStatus = 'Draft' AND Language = 'en_US' AND UrlName NOT IN :hold
];
for (Knowledge__kav k : drafts) {
    k.IsVisibleInPkb = true;
    k.IsVisibleInCsp = true;
}
update drafts;
for (Knowledge__kav k : drafts) {
    KbManagement.PublishingService.publishArticle(k.KnowledgeArticleId, true);
}
System.debug('Published: ' + drafts.size());
