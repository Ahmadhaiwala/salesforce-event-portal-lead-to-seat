// The help articles for the portal: the published articles that are ticked for the Public Knowledge Base channel.
//
// search(term): with a blank term, every public article (grouped on the page by its Support Topics category); with
// words, the articles that match them, best first. Matching is done here, not by the database search, so a new article
// can be found the moment it is published and the result does not depend on a search index. The set of public
// articles is small (a FAQ), so reading them all and scoring them is cheap. Only text the staff wrote is returned.
// No security check is needed to read: everything returned is public by design.
// "without sharing" and API 62.0 for the same guest-user reasons as RegistrationHandler.
public without sharing class FaqService {

    public static final Integer MAX_ARTICLES = 200;
    public static final Integer MAX_MATCHES = 8;
    @TestVisible private static final Set<String> SKIP = new Set<String>{
        'the', 'and', 'for', 'was', 'were', 'are', 'did', 'does', 'how', 'what', 'why', 'when', 'can', 'cant', 'not', 'but',
        'with', 'this', 'that', 'have', 'has', 'had', 'you', 'your', 'from', 'into', 'about', 'still', 'get', 'got'
    };

    public class Article {
        @AuraEnabled public String id;
        @AuraEnabled public String title;
        @AuraEnabled public String summary;
        // HTML written by the staff in the Knowledge tab
        @AuraEnabled public String answer;
        // the Support Topics category, for example "Payments and refunds"
        @AuraEnabled public String category;
    }

    @AuraEnabled
    public static List<Article> search(String term) {
        List<Knowledge__kav> all = [
            SELECT Id, Title, Summary, Answer__c
            FROM Knowledge__kav
            WHERE PublishStatus = 'Online' AND Language = 'en_US' AND IsVisibleInPkb = true
            ORDER BY Title
            LIMIT :MAX_ARTICLES
        ];
        Map<Id, String> categoryOf = new Map<Id, String>();
        if (!all.isEmpty()) {
            for (Knowledge__DataCategorySelection s : [
                SELECT ParentId, DataCategoryName FROM Knowledge__DataCategorySelection WHERE ParentId IN :all
            ]) {
                categoryOf.put(s.ParentId, s.DataCategoryName.replace('_', ' '));
            }
        }
        List<String> words = wordsOf(term);
        List<Scored> picked = new List<Scored>();
        for (Knowledge__kav k : all) {
            Integer score = words.isEmpty() ? 1 : scoreOf(k, words);
            if (score > 0) {
                picked.add(new Scored(k, score));
            }
        }
        if (!words.isEmpty()) {
            picked.sort();
        }
        List<Article> out = new List<Article>();
        for (Scored s : picked) {
            if (!words.isEmpty() && out.size() >= MAX_MATCHES) {
                break;
            }
            Article a = new Article();
            a.id = s.k.Id;
            a.title = s.k.Title;
            a.summary = s.k.Summary;
            a.answer = s.k.Answer__c;
            a.category = categoryOf.containsKey(s.k.Id) ? categoryOf.get(s.k.Id) : 'General';
            out.add(a);
        }
        return out;
    }

    // the words worth matching: letters and digits, at least 3 long, without filler words
    @TestVisible
    private static List<String> wordsOf(String term) {
        List<String> out = new List<String>();
        if (String.isBlank(term)) {
            return out;
        }
        for (String w : term.left(200).toLowerCase().split('[^a-z0-9]+')) {
            if (w.length() >= 3 && !SKIP.contains(w) && !out.contains(w)) {
                out.add(w);
            }
        }
        return out;
    }

    // a word in the title counts 5, in the summary 3, in the answer 1
    private static Integer scoreOf(Knowledge__kav k, List<String> words) {
        String title = (k.Title == null ? '' : k.Title).toLowerCase();
        String summary = (k.Summary == null ? '' : k.Summary).toLowerCase();
        String answer = (k.Answer__c == null ? '' : k.Answer__c.stripHtmlTags()).toLowerCase();
        Integer score = 0;
        for (String w : words) {
            if (title.contains(w)) { score += 5; }
            if (summary.contains(w)) { score += 3; }
            if (answer.contains(w)) { score += 1; }
        }
        return score;
    }

    // best score first, then title
    private class Scored implements Comparable {
        Knowledge__kav k;
        Integer score;
        Scored(Knowledge__kav k, Integer score) { this.k = k; this.score = score; }
        public Integer compareTo(Object other) {
            Scored o = (Scored) other;
            if (score != o.score) {
                return score > o.score ? -1 : 1;
            }
            return k.Title.compareTo(o.k.Title);
        }
    }
}
