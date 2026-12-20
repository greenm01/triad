(defn triad/layout-center-tile [ctx]
  (def tag (ctx :tag))
  (def windows (triad/layout-flatten-windows (tag :columns)))
  (def n (length windows))
  (if (= n 0)
    []
    (do
      (def c (triad/layout-common ctx))
      (def instructions @[])
      (def weights (triad/layout-tile-weights ctx))
      (def m-count (min n (tag :master-count)))
      (def s-count (- n m-count))
      (def side-left (triad/layout-idiv (+ s-count 1) 2))
      (def side-right (- s-count side-left))
      (def master-w (if (> s-count 0)
                      (math/floor (* (c :usable-w)
                                     (triad/layout-clamp-ratio
                                       (tag :master-split-ratio))))
                      (c :usable-w)))
      (def side-total
        (max 0 (- (c :usable-w) master-w
                  (if (> side-left 0) (c :inner-gap) 0)
                  (if (> side-right 0) (c :inner-gap) 0))))
      (def left-w (if (and (> side-left 0) (> side-right 0))
                    (triad/layout-idiv side-total 2)
                    (if (> side-left 0) side-total 0)))
      (def right-w (if (> side-right 0) (- side-total left-w) 0))
      (def master-x (+ (c :usable-x)
                       (if (> side-left 0) (+ left-w (c :inner-gap)) 0)))
      (defn add-stack [ids x w]
        (when (> (length ids) 0)
          (def heights (triad/layout-weighted-extents
                         ids weights (c :usable-h) (c :inner-gap)))
          (var y (c :usable-y))
          (for i 0 (length ids)
            (def h (heights i))
            (array/push instructions
              {:window-id (ids i) :x x :y y :w w :h h})
            (set y (+ y h (c :inner-gap))))))
      (def left-ids @[])
      (def right-ids @[])
      (for i 0 s-count
        (if (= (% i 2) 0)
          (array/push left-ids (windows (+ m-count i)))
          (array/push right-ids (windows (+ m-count i)))))
      (add-stack left-ids (c :usable-x) left-w)
      (when (> m-count 0)
        (def heights (triad/layout-weighted-extents
                       (array/slice windows 0 m-count) weights
                       (c :usable-h) (c :inner-gap)))
        (var y (c :usable-y))
        (for i 0 m-count
          (def mh (heights i))
          (array/push instructions
            {:window-id (windows i)
             :x master-x
             :y y
             :w master-w
             :h mh})
          (set y (+ y mh (c :inner-gap)))))
      (add-stack right-ids
                 (+ master-x master-w (if (> side-right 0) (c :inner-gap) 0))
                 right-w)
      instructions)))

(triad/def-layout :center-tile triad/layout-center-tile)
