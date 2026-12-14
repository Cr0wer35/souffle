// What an article can use without importing it: <Press />, <Signs />…
import More from "../../../components/MoreLink.astro";
import Headline from "./Headline.astro";
import Press from "./Press.astro";
import Signs from "./Signs.astro";
import Trial from "./Trial.astro";

export const PIECES = { Headline, More, Press, Signs, Trial };
