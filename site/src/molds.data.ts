// Made by scripts/make_site_molds.py from the app's Swift sources. Don't edit by hand.
export const DATA = {
 "molds": [
  {
   "id": "music",
   "category": "creative",
   "keywords": [
    "guitar",
    "piano",
    "violin",
    "cello",
    "drums",
    "bass",
    "ukulele",
    "flute",
    "saxophone",
    "sing",
    "singing",
    "song",
    "songs",
    "music",
    "instrument"
   ],
   "looseKeywords": [
    "practice",
    "practicing",
    "practise"
   ],
   "unitPicks": [
    "15 min",
    "1 song",
    "1 chord change"
   ],
   "subjectPrompt": "What will you practice?",
   "subjectExample": "Guitar, piano",
   "unitPrompt": "How much is one session?",
   "timed": "Practice {subject} for {unit}",
   "timedAlone": "Practice for {unit}",
   "counted": "Practice {unit} on {subject}",
   "countedAlone": "Practice {unit}",
   "rewords": []
  },
  {
   "id": "story",
   "category": "creative",
   "keywords": [
    "story",
    "stories",
    "poem",
    "poems",
    "poetry",
    "novel",
    "lyrics",
    "songwriting",
    "screenplay",
    "journal",
    "journaling",
    "write a book",
    "writing a book",
    "creative writing"
   ],
   "looseKeywords": [],
   "unitPicks": [
    "200 words",
    "1 page",
    "20 min"
   ],
   "subjectPrompt": "What are you writing?",
   "subjectExample": "A short story, a poem",
   "unitPrompt": "How much is one session?",
   "timed": "Work on {subject} for {unit}",
   "timedAlone": "Write for {unit}",
   "counted": "Write {unit} of {subject}",
   "countedAlone": "Write {unit}",
   "rewords": [
    {
     "keywords": [
      "journal",
      "journaling"
     ],
     "suggestions": [
      "Journal for 10 min",
      "Write 1 journal page"
     ]
    }
   ]
  },
  {
   "id": "making",
   "category": "creative",
   "keywords": [
    "draw",
    "drawing",
    "drawings",
    "sketch",
    "sketches",
    "sketching",
    "sketchbook",
    "doodle",
    "doodling",
    "paint",
    "painting",
    "paintings",
    "watercolor",
    "watercolors",
    "watercolour",
    "watercolours",
    "art",
    "artwork",
    "illustrate",
    "illustration",
    "illustrations",
    "comic",
    "comics",
    "calligraphy",
    "lettering",
    "design",
    "designing",
    "photo",
    "photos",
    "photography",
    "filming",
    "video",
    "videos",
    "animate",
    "animation",
    "craft",
    "crafts",
    "crafting",
    "knit",
    "knitting",
    "crochet",
    "sew",
    "sewing",
    "embroider",
    "embroidery",
    "pottery",
    "ceramics",
    "sculpt",
    "sculpture",
    "origami",
    "collage",
    "woodworking",
    "dance",
    "dancing",
    "creative",
    "create",
    "creating"
   ],
   "looseKeywords": [],
   "unitPicks": [
    "20 min",
    "1 sketch",
    "1 page"
   ],
   "subjectPrompt": "What are you making?",
   "subjectExample": "Watercolors, my sketchbook",
   "unitPrompt": "How much is one session?",
   "timed": "Work on {subject} for {unit}",
   "timedAlone": "Make something for {unit}",
   "counted": "Finish {unit} of {subject}",
   "countedAlone": "Finish {unit}",
   "rewords": [
    {
     "keywords": [
      "draw",
      "drawing",
      "sketch",
      "sketching"
     ],
     "suggestions": [
      "Draw for 20 min",
      "Finish 1 sketch"
     ]
    },
    {
     "keywords": [
      "paint",
      "painting"
     ],
     "suggestions": [
      "Paint for 20 min",
      "Finish 1 small painting"
     ]
    },
    {
     "keywords": [
      "dance",
      "dancing"
     ],
     "suggestions": [
      "Dance for 20 min",
      "Learn 1 routine"
     ]
    },
    {
     "keywords": [
      "photo",
      "photos",
      "photography"
     ],
     "suggestions": [
      "Take 5 photos",
      "Edit 1 photo"
     ]
    }
   ]
  },
  {
   "id": "writing",
   "category": "projects",
   "keywords": [
    "essay",
    "blog",
    "writing"
   ],
   "looseKeywords": [
    "write"
   ],
   "unitPicks": [
    "200 words",
    "1 page",
    "20 min"
   ],
   "subjectPrompt": "What are you writing?",
   "subjectExample": "My essay, a blog post",
   "unitPrompt": "How much is one session?",
   "timed": "Work on {subject} for {unit}",
   "timedAlone": "Write for {unit}",
   "counted": "Write {unit} of {subject}",
   "countedAlone": "Write {unit}",
   "rewords": []
  },
  {
   "id": "project",
   "category": "projects",
   "keywords": [
    "code",
    "coding",
    "programming",
    "ship",
    "app",
    "website",
    "side project",
    "portfolio"
   ],
   "looseKeywords": [
    "build",
    "project",
    "projects"
   ],
   "unitPicks": [
    "1 small task",
    "30 min",
    "1 fix"
   ],
   "subjectPrompt": "What are you working on?",
   "subjectExample": "My portfolio site, an app",
   "unitPrompt": "How much is one session?",
   "timed": "Work on {subject} for {unit}",
   "timedAlone": "Work on a project for {unit}",
   "counted": "Finish {unit} for {subject}",
   "countedAlone": "Finish {unit}",
   "rewords": []
  },
  {
   "id": "reading",
   "category": "academic",
   "keywords": [
    "read",
    "reading",
    "book",
    "books"
   ],
   "looseKeywords": [],
   "unitPicks": [
    "15 pages",
    "1 chapter",
    "20 min"
   ],
   "subjectPrompt": "Which book or topic?",
   "subjectExample": "Dune, a history book",
   "unitPrompt": "How much is one session?",
   "timed": "Read {subject} for {unit}",
   "timedAlone": "Read for {unit}",
   "counted": "Read {unit} of {subject}",
   "countedAlone": "Read {unit}",
   "rewords": []
  },
  {
   "id": "study",
   "category": "academic",
   "keywords": [
    "study",
    "studying",
    "exam",
    "exams",
    "homework",
    "math",
    "class",
    "course",
    "language",
    "spanish",
    "french"
   ],
   "looseKeywords": [
    "learn",
    "learning",
    "review",
    "revise"
   ],
   "unitPicks": [
    "25 min",
    "1 chapter",
    "1 problem set"
   ],
   "subjectPrompt": "Which subject or class?",
   "subjectExample": "Calculus, Spanish",
   "unitPrompt": "How much is one session?",
   "timed": "Study {subject} for {unit}",
   "timedAlone": "Study for {unit}",
   "counted": "Work through {unit} in {subject}",
   "countedAlone": "Work through {unit}",
   "rewords": []
  },
  {
   "id": "movement",
   "category": "fitness",
   "keywords": [
    "run",
    "running",
    "jog",
    "jogging",
    "walk",
    "walking",
    "walks",
    "gym",
    "exercise",
    "exercising",
    "workout",
    "workouts",
    "work out",
    "working out",
    "in shape",
    "fit",
    "fitter",
    "fitness",
    "stronger",
    "swim",
    "swimming",
    "bike",
    "biking",
    "cycle",
    "cycling",
    "yoga",
    "stretch",
    "stretching",
    "lift",
    "lifting",
    "weights",
    "cardio"
   ],
   "looseKeywords": [
    "active",
    "healthy",
    "healthier"
   ],
   "unitPicks": [
    "20 min",
    "30 min",
    "3 km"
   ],
   "subjectPrompt": "How will you move?",
   "subjectExample": "Run, walk, lift weights",
   "unitPrompt": "How much is one session?",
   "timed": "{subject} for {unit}",
   "timedAlone": "Work out for {unit}",
   "counted": "{subject} {unit}",
   "countedAlone": "Cover {unit}",
   "rewords": [
    {
     "keywords": [
      "eat",
      "eating"
     ],
     "suggestions": [
      "Cook 1 meal at home",
      "Eat 2 pieces of fruit"
     ]
    },
    {
     "keywords": [
      "run",
      "running",
      "jog",
      "jogging"
     ],
     "suggestions": [
      "Run 20 min",
      "Run 3 km"
     ]
    },
    {
     "keywords": [
      "walk",
      "walking",
      "walks"
     ],
     "suggestions": [
      "Walk 20 min",
      "Walk 2 km"
     ]
    },
    {
     "keywords": [
      "exercise",
      "exercising",
      "workout",
      "workouts",
      "work out",
      "working out",
      "in shape",
      "fit",
      "fitter",
      "fitness",
      "stronger",
      "cardio",
      "active",
      "healthy",
      "healthier"
     ],
     "suggestions": [
      "30 min walk",
      "Run 3 km"
     ]
    }
   ]
  },
  {
   "id": "custom",
   "category": "custom",
   "keywords": [],
   "looseKeywords": [],
   "unitPicks": [
    "10 min",
    "20 min",
    "30 min"
   ],
   "subjectPrompt": "What does one finished session look like?",
   "subjectExample": "Tidy one shelf",
   "unitPrompt": "How long or how many? (optional)",
   "timed": "{subject} for {unit}",
   "timedAlone": "",
   "counted": "{subject} ({unit})",
   "countedAlone": "",
   "rewords": [
    {
     "keywords": [
      "sleep"
     ],
     "suggestions": [
      "Lights out by 11 pm",
      "No phone for 30 min before bed"
     ]
    },
    {
     "keywords": [
      "phone",
      "screen",
      "scroll",
      "scrolling"
     ],
     "suggestions": [
      "No phone for 1 hour",
      "Phone away by 10 pm"
     ]
    },
    {
     "keywords": [
      "meditate",
      "meditation"
     ],
     "suggestions": [
      "Meditate for 5 min",
      "Take 10 slow breaths"
     ]
    },
    {
     "keywords": [],
     "suggestions": [
      "Spend 10 min on it",
      "Finish 1 small part"
     ]
    }
   ]
  }
 ],
 "movements": [
  {
   "keywords": [
    "run",
    "running",
    "jog",
    "jogging"
   ],
   "action": "Run"
  },
  {
   "keywords": [
    "walk",
    "walking",
    "walks"
   ],
   "action": "Walk"
  },
  {
   "keywords": [
    "swim",
    "swimming"
   ],
   "action": "Swim"
  },
  {
   "keywords": [
    "bike",
    "biking",
    "cycle",
    "cycling"
   ],
   "action": "Cycle"
  },
  {
   "keywords": [
    "yoga"
   ],
   "action": "Do yoga"
  },
  {
   "keywords": [
    "stretch",
    "stretching"
   ],
   "action": "Stretch"
  },
  {
   "keywords": [
    "lift",
    "lifting",
    "weights"
   ],
   "action": "Lift weights"
  },
  {
   "keywords": [
    "gym"
   ],
   "action": "Go to the gym"
  }
 ],
 "fillers": [
  "a",
  "an",
  "at",
  "back",
  "be",
  "better",
  "bit",
  "book",
  "books",
  "build",
  "code",
  "coding",
  "consistently",
  "create",
  "creating",
  "creative",
  "daily",
  "day",
  "do",
  "draw",
  "drawing",
  "each",
  "every",
  "finish",
  "for",
  "get",
  "good",
  "i",
  "improve",
  "in",
  "into",
  "learn",
  "learning",
  "less",
  "make",
  "month",
  "more",
  "of",
  "often",
  "on",
  "paint",
  "painting",
  "play",
  "playing",
  "practice",
  "practicing",
  "practise",
  "read",
  "reading",
  "regularly",
  "review",
  "reviewing",
  "ship",
  "sketch",
  "sketching",
  "some",
  "start",
  "study",
  "studying",
  "the",
  "to",
  "try",
  "up",
  "want",
  "week",
  "with",
  "work",
  "working",
  "write",
  "writing"
 ],
 "broadPhrases": [
  "more",
  "less",
  "better",
  "regularly",
  "consistently",
  "often",
  "get into",
  "work on",
  "start",
  "try",
  "improve",
  "healthy",
  "healthier",
  "stronger",
  "fitter",
  "get fit",
  "get good",
  "learn to",
  "in shape"
 ],
 "bareActivities": [
  "meditate",
  "meditation",
  "sleep"
 ],
 "numberWords": [
  "one",
  "two",
  "three",
  "four",
  "five",
  "six",
  "seven",
  "eight",
  "nine",
  "ten",
  "twenty",
  "thirty",
  "half",
  "once",
  "twice"
 ],
 "timeUnits": [
  "min",
  "mins",
  "minute",
  "minutes",
  "hour",
  "hours",
  "hr",
  "hrs",
  "sec",
  "secs",
  "seconds"
 ],
 "units": [
  "km",
  "kilometer",
  "kilometers",
  "mile",
  "miles",
  "meters",
  "lap",
  "laps",
  "steps",
  "rep",
  "reps",
  "sets",
  "page",
  "pages",
  "chapter",
  "chapters",
  "unit",
  "lesson",
  "lessons",
  "word",
  "words",
  "song",
  "songs",
  "problems"
 ],
 "errandVerbs": [
  "buy",
  "order",
  "pay",
  "pick",
  "call",
  "email",
  "text",
  "book",
  "return",
  "renew",
  "cancel",
  "schedule",
  "submit"
 ],
 "errandPhrases": [
  "walk the dog",
  "walk dog",
  "run errands",
  "run to",
  "read email",
  "read emails"
 ]
};
