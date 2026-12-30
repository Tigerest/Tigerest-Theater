package top.tigerest.theater

import org.junit.Assert.*
import org.junit.Test

class AskedFilmTest {
    private val film = AskedFilm()

    @Test fun aFilmIsWaitedForUntilItIsLoaded() {
        assertFalse(film.waiting(0)); film.asked(100); assertTrue(film.waiting(6000))
        film.sessionBegins(); film.asked(6100); assertTrue(film.waiting(6200))
        assertTrue(film.loaded(6300)); assertFalse(film.waiting(6300))
    }
    @Test fun oneThatNeverComesIsNotWaitedForForEver() {
        film.asked(0); assertTrue(film.waiting(AskedFilm.LIMIT_MS - 1)); assertFalse(film.waiting(AskedFilm.LIMIT_MS))
        film.asked(100_000); film.cancelled(); assertFalse(film.waiting(100_000)); assertTrue("a page may load without asking", film.loaded(100_001))
    }
    @Test fun aFilmGivenUpDoesNotOpenWhenTheServerAnswersAtLast() {
        film.asked(0); assertTrue(film.decline(1000)); assertFalse(film.waiting(1000))
        // The page knows nothing of it and goes on: a session, the player's own word, the load.
        film.sessionBegins(); film.asked(6000); assertFalse("no second black", film.waiting(6000)); assertFalse(film.loaded(6010))
        // That is settled now.
        film.sessionEnds(); film.asked(7000); assertTrue(film.waiting(7000)); assertTrue(film.loaded(7100))
    }
    @Test fun anotherFilmPressedAfterOneWasGivenUpIsWanted() {
        film.asked(0); film.decline(1000); film.asked(2000); assertTrue(film.waiting(2000)); film.sessionBegins(); film.asked(2500); assertTrue(film.loaded(2600))
    }
    @Test fun aPageThatIsLostInMidFilmTakesItsSessionAlong() {
        film.asked(0); film.sessionBegins(); film.loaded(100)
        // The page died or was opened anew: it never says that the session is over.
        film.pageLost(); film.asked(10_000); film.decline(11_000); assertFalse("the first film of the new page, given up", film.waiting(11_000))
        film.asked(12_000); assertTrue("another one was pressed", film.waiting(12_000)); assertTrue(film.loaded(13_000))
    }
    @Test fun givenUpIsForgottenAfterAWhile() {
        film.asked(0); film.decline(1000); assertTrue(film.loaded(1000 + AskedFilm.LIMIT_MS))
    }
    @Test fun goingBackFromAFilmThatRunsGivesNothingUp() {
        film.asked(0); film.loaded(100); assertFalse(film.decline(5000)); assertTrue(film.loaded(6000))
    }
    @Test fun theNextEpisodeIsWaitedForAMomentAndThenAsLongAsAnyOther() {
        film.next(0, AskedFilm.NEXT_MS); assertTrue(film.waiting(900)); assertFalse("nothing followed", film.waiting(1000))
        film.next(2000, AskedFilm.NEXT_MS); film.asked(2500); assertTrue(film.waiting(9000))
    }
    @Test fun anEpisodeChosenInMidFilmTakesItsPlaceUntilThatHasStopped() {
        film.next(0, AskedFilm.CHOSEN_MS, replaces = true); assertTrue(film.replaces); film.stopped(); assertFalse(film.replaces); assertTrue(film.waiting(100))
        film.next(5000, AskedFilm.CHOSEN_MS, replaces = true); film.decline(5100); assertFalse(film.replaces)
    }
}

class StartWordsTest {
    private val words = StartWords()

    @Test fun aQuickStartSaysNothing() { for (now in 0L..3900L step 100) assertNull(words.note(now, StartWords.Step.SERVER)); assertNull(words.note(4000, null)) }
    @Test fun aSlowOneSaysWhatIsWaitedForAndHowToLeave() {
        words.note(0, StartWords.Step.SERVER); assertEquals(StartWords.Step.SERVER.soon(), words.note(4000, StartWords.Step.SERVER))
        // The steps are one wait: the next one speaks at once.
        assertEquals(StartWords.Step.FILE.soon(), words.note(6000, StartWords.Step.FILE)); assertEquals(StartWords.Step.FILE.soon(), words.note(20_900, StartWords.Step.FILE))
        assertEquals(StartWords.Step.FILE.long(), words.note(21_000, StartWords.Step.FILE)); assertEquals(StartWords.Step.PICTURE.soon(), words.note(22_000, StartWords.Step.PICTURE))
    }
    @Test fun thePhoneIsBlamedForAMissingPictureOnlyWhenTheDataAreThere() {
        val picture = StartWords.Step.PICTURE; var asked = 0; var empty = true; val dry = { asked++; empty }
        words.note(0, StartWords.Step.FILE, dry); words.note(1000, picture, dry); assertEquals("the player is not asked before it is said", 0, asked)
        assertEquals(picture.soon(dry = true), words.note(4000, picture, dry)); assertEquals(picture.long(dry = true), words.note(16_000, picture, dry))
        empty = false; assertEquals(picture.long(dry = false), words.note(16_500, picture, dry)); assertEquals(3, asked)
    }
    @Test fun anotherFilmIsANewWait() { words.note(0, StartWords.Step.SERVER); words.note(9000, StartWords.Step.SERVER); words.note(9100, null); assertNull(words.note(9200, StartWords.Step.SERVER)) }
}
