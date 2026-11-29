package kr.icare.icare_home;

import android.content.pm.ApplicationInfo;
import org.junit.Test;
import static org.junit.Assert.assertEquals;

public class AppMetadataTest {
    @Test public void usesAndroidCategoriesAndNeverGuessesUnknownValues() {
        assertEquals("game", AppMetadata.category(ApplicationInfo.CATEGORY_GAME));
        assertEquals("social", AppMetadata.category(ApplicationInfo.CATEGORY_SOCIAL));
        assertEquals("video", AppMetadata.category(ApplicationInfo.CATEGORY_VIDEO));
        assertEquals("other", AppMetadata.category(ApplicationInfo.CATEGORY_UNDEFINED));
        assertEquals("other", AppMetadata.category(999));
    }
}
