package com.fqapp.fqapp

import org.junit.Assert.assertEquals
import org.junit.Test

class ComicRegionTest {
    @Test fun boundsPixelAreaAndBothEdgesIncludingPartialRows() {
        assertEquals(1, comicRegionSample(1024, 2048))
        assertEquals(2, comicRegionSample(1025, 2048))
        assertEquals(4, comicRegionSample(8193, 100))
        assertEquals(4, comicRegionSample(100, 8193))
        assertEquals(4, comicRegionSample(4096, 4096))
    }
}
