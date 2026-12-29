open! Core
module Incr = Incremental.Make ()
module Collate = Incr_map_collate

(* The result of a fold must not depend on whether the data had to be sorted. *)
let%expect_test "finalize is applied to sorted and unsorted data" =
  let fold =
    Collate.Fold.create
      ~init:0
      ~add:(fun ~key:_ ~data:_ acc -> acc + 1)
      ~remove:(fun ~key:_ ~data:_ acc -> acc - 1)
      ~finalize:(fun n -> -n)
      ()
  in
  List.iter [ false; true ] ~f:(fun reversed ->
    let map = Incr.Var.create (String.Map.of_alist_exn [ "A", 1; "B", 2; "C", 3 ]) in
    let collate =
      Incr.Var.create
        ({ filter = ()
         ; order = reversed
         ; key_range = All_rows
         ; rank_range = All_rows
         ; widen_range_by = 0, 0
         }
         : _ Collate.Collate_params.t)
    in
    let t =
      Collate.collate_and_fold
        ~filter:
          (Collate.Filter.by_predicate
             ~filter_equal:Unit.equal
             ~filter_to_predicate:(fun () -> None)
             ())
        ~order_to_compare:(fun reversed ->
          if reversed then Collate.Compare.Reversed else Unchanged)
        ~order_equal:Bool.equal
        ~fold
        (Incr.Var.watch map)
        (Incr.Var.watch collate)
    in
    let result = Incr.observe (Collate.fold_result t) in
    Incr.stabilize ();
    print_s [%message (reversed : bool) ~result:(Incr.Observer.value_exn result : int)]);
  [%expect
    {|
    ((reversed false) (result -3))
    ((reversed true) (result -3))
    |}]
;;
